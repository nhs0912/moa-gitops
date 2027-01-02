# moa-gitops

## 기본 배포 대상

Pi 5의 기본 서비스는 **아멘모아 dev**입니다. 신규 설치 시 아래 두 파일만 등록합니다. 기존 클러스터는 Argo CD가 `main`의 `workloads/amenmoa/overlays/dev`를 자동 동기화합니다.

```sh
kubectl apply -f projects/amenmoa-project.yaml
kubectl apply -f apps/amenmoa-dev/application.yaml
```

### 사진모아 dev 일시 중지

기존 `sajin-moa-dev` Application은 유지합니다. 사진모아 dev 오버레이의 `replicas`가 프런트엔드, 백엔드와 Redis를 모두 0으로 고정합니다. 서비스와 Ingress는 남아 있지만 요청을 처리할 파드는 없습니다. Redis PVC와 네임스페이스를 유지하기 위해 Application을 삭제하거나 리소스 목록에서 볼륨을 제거하지 않습니다. `apps/dev/application.yaml`은 사진모아의 구형 설정으로 신규 등록에 사용하지 않습니다.

동기화 후 `kubectl -n sajin-moa-dev get deployment,pvc`로 세 Deployment가 0/0이고 PVC가 Bound인지 확인합니다. 재개할 때는 `workloads/sajin-moa/overlays/dev/kustomization.yaml`에서 Redis만 먼저 1로 변경하고, 준비 상태와 데이터 복구를 확인한 뒤 백엔드와 프런트엔드를 차례로 복구합니다.

## 아멘모아 dev

아멘모아 dev는 `amenmoa-dev` 네임스페이스에서 Spring Boot API, Flutter 웹, MySQL 8.4, Redis 7.4를 실행합니다. MySQL은 5Gi, Redis는 1Gi PVC를 사용합니다. Flutter 웹은 현재 Supabase 인증을 사용합니다. 같은 주소의 `/api/` 경로는 Spring Boot로 전달됩니다.

### Kustomize 구조

`workloads/amenmoa/base`에 프런트엔드와 백엔드의 공통 Deployment, Service, 헬스 체크 설정을 둡니다. `workloads/amenmoa/overlays/dev`는 dev 네임스페이스, 이미지 태그, Spring 프로필, DB·Redis 연결과 Secret 참조를 정의하고 dev용 MySQL과 Redis를 배포합니다.

stg나 prod를 추가할 때는 새 overlay에서 `../../base`를 참조하고 해당 환경의 네임스페이스, 이미지 태그, Spring 프로필, DB·Redis 연결과 Secret 참조를 지정합니다. Argo CD Application과 AppProject의 배포 대상도 해당 환경에 맞게 등록합니다.

### 인증 모드

Pi 5 dev 백엔드는 `AUTH_MODE=supabase`로 시작합니다. `SUPABASE_URL`은 Flutter가 로그인에 사용하는 프로젝트 주소와 일치해야 합니다. Spring Boot는 이 프로젝트의 공개 키로 사용자 토큰을 검증합니다.

Spring 자체 인증으로 전환할 때는 dev overlay의 백엔드 ConfigMap과 `amenmoa_front/config/auth.dev.json`의 `AUTH_MODE`를 모두 `spring`으로 설정합니다. 프런트 변경을 `dev`에 푸시하면 CI가 이 설정을 포함한 새 웹 이미지를 빌드합니다. 백엔드 설정과 프런트 이미지가 같은 배포에 반영됐는지 확인합니다. 웹은 기본적으로 같은 주소의 `/api/`에 연결합니다.

Spring 자체 인증에는 `amenmoa-dev-secrets`의 `AUTH_JWT_SECRET`과 Redis 설정이 필요합니다. 전환하면 사용자는 선택한 방식으로 다시 로그인해야 합니다. Supabase 사용자도 Spring 방식으로 로그인해야 하는 경우, 전환 전에 해당 회원 연결과 Spring 비밀번호 등록이 필요합니다.

### GitHub Actions 자동 배포

`amenmoa_back` 또는 `amenmoa_front`의 `dev`에 푸시하면 GitHub Actions가 소스를 검사하고 빌드합니다. 공통 워크플로가 Docker Hub에 `linux/arm64`와 `linux/amd64` 이미지를 하나의 태그로 게시하고 두 플랫폼을 확인한 뒤, 해당 서비스의 `newTag`만 이 저장소의 `main`에 갱신합니다. Argo CD는 이 커밋을 읽어 pi5의 `amenmoa-dev`에 동기화합니다.

두 소스 저장소의 **Settings → Secrets and variables → Actions → Repository secrets**에서 배포 인증을 관리합니다.

| 시크릿 | 값 |
| --- | --- |
| `DOCKERHUB_TOKEN` | `nhs0912`의 `amenmoa-backend`, `amenmoa-frontend` 이미지 저장소에 게시할 수 있는 Docker Hub 액세스 토큰 |
| `MOA_GITOPS_SSH_KEY` | `nhs0912/moa-gitops`에 등록된 쓰기 가능한 전용 Deploy Key의 개인키 |

Docker Hub에 위 이미지 저장소를 준비합니다. 공개 저장소는 pi5에서 바로 가져올 수 있고, 비공개 저장소를 쓰려면 클러스터에 이미지 가져오기 인증을 구성합니다. Deploy Key를 교체할 때는 새 공개키를 GitOps 저장소의 **Settings → Deploy keys**에 쓰기 권한으로 등록하고, 해당 소스 저장소의 시크릿을 갱신합니다.

시크릿을 추가한 뒤 각 저장소의 최신 `dev` Actions 실행을 전체 재실행하거나 새 커밋을 푸시합니다. Actions의 **Update the dev overlay** 단계와 Argo CD의 `amenmoa-dev` 동기화 상태를 확인합니다.

### 텔레그램 알림

`amenmoa_back`과 `amenmoa_front` 각각의 **Settings → Secrets and variables → Actions**에 `TELEGRAM_BOT_TOKEN`과 `TELEGRAM_CHAT_ID`를 등록합니다. 각 저장소의 워크플로는 빌드 시작과 검사 실패를 알리고, 두 Secret을 공통 워크플로에 전달합니다. 공통 워크플로는 GitOps 갱신 전에 이미지 게시 결과를 알립니다. 두 Secret 중 하나라도 비어 있으면 알림을 건너뜁니다.

공통 워크플로가 있는 `moa-gitops/main`을 먼저 갱신한 뒤 백엔드와 프런트의 워크플로를 반영합니다.

실제 배포 알림은 Pi 5의 Argo CD Notifications에서 설정합니다. 설치 버전의 알림 카탈로그를 적용하고 `argocd-notifications-secret`에 `telegram-token`을 등록한 뒤, `argocd-notifications-cm`의 `data`에 아래 설정을 병합합니다.

```yaml
service.telegram: |
  token: $telegram-token
```

`apps/amenmoa-dev/application.yaml`의 `metadata.annotations`에 실제 채팅 ID로 `notifications.argoproj.io/subscribe.on-sync-running.telegram`과 `notifications.argoproj.io/subscribe.on-deployed.telegram`을 구독합니다. 동기화 실패도 받으려면 `notifications.argoproj.io/subscribe.on-sync-failed.telegram`을 추가합니다. `on-deployed`는 동기화가 성공하고 앱이 Healthy에 도달하면 발송합니다. [Argo CD 텔레그램 설정](https://argo-cd.readthedocs.io/en/stable/operator-manual/notifications/services/telegram/)

### 이미지 빌드

`moa-gitops`, `amenmoa_back`, `amenmoa_front`를 같은 상위 디렉터리에 두고 각 소스 저장소에서 배포할 dev 커밋을 체크아웃합니다. JDK 25, Flutter 3.47.9 stable, Docker가 필요합니다. Rancher Desktop 로컬 배포는 같은 이미지 저장소를 공유하는 Moby 엔진을 사용합니다.

```sh
export JAVA_HOME="$(/usr/libexec/java_home -v 25)"  # macOS
DOCKER_CONTEXT=rancher-desktop ./scripts/build-amenmoa-dev-images.sh
```

스크립트는 각 소스 저장소의 HEAD를 빌드하고 `dev-<커밋 앞 12자리>` 태그를 출력합니다. 소스 커밋이 바뀌면 `workloads/amenmoa/overlays/dev/kustomization.yaml`의 `newTag`를 출력값에 맞춰 갱신합니다. 다른 클러스터에서 사용하려면 해당 노드 아키텍처로 빌드한 이미지를 컨테이너 레지스트리에 먼저 게시합니다.

### Secret 준비와 배포

아래 예제는 Rancher Desktop을 사용합니다. 다른 클러스터에 배포할 때는 해당 컨텍스트 이름으로 `dev_context`를 설정합니다. 기본 StorageClass가 있는지 확인하고, 대상 클러스터에서 처음 한 번만 네임스페이스와 Secret을 준비합니다. 시작 시 Flyway가 MySQL의 스키마를 초기화합니다.

```sh
dev_context=rancher-desktop
kubectl --context="$dev_context" get storageclass
kubectl --context="$dev_context" apply -f workloads/amenmoa/overlays/dev/namespace.yaml

(
  set -eu
  umask 077
  secret_file=$(mktemp)
  trap 'rm -f "$secret_file"' EXIT
  {
    printf 'DB_USERNAME=amenmoa\n'
    for key in DB_PASSWORD MYSQL_ROOT_PASSWORD REDIS_PASSWORD AUTH_JWT_SECRET; do
      value=$(openssl rand -hex 32)
      printf '%s=%s\n' "$key" "$value"
    done
  } > "$secret_file"
  kubectl --context="$dev_context" -n amenmoa-dev create secret generic amenmoa-dev-secrets --from-env-file="$secret_file"
)
```

Redis 비밀번호에는 위 예제처럼 URL에 안전한 16진수 문자열을 사용합니다. PVC를 재사용할 때는 기존 Secret을 유지합니다. MySQL 이미지는 데이터가 처음 생성될 때만 계정과 비밀번호를 초기화합니다.

**Rancher Desktop에서 직접 확인**

```sh
kubectl kustomize workloads/amenmoa/overlays/dev
kubectl --context="$dev_context" apply -k workloads/amenmoa/overlays/dev
```

**Argo CD로 배포**

Argo CD가 설치된 클러스터에서, 이미지가 노드에서 풀 가능한 상태인지 확인하고 GitOps 커밋을 원격 `main`에 반영한 뒤 실행합니다.

```sh
kubectl --context="$dev_context" apply -f projects/amenmoa-project.yaml
kubectl --context="$dev_context" apply -f apps/amenmoa-dev/application.yaml
```

### 배포 확인

#### 아멘모아 dev 공개 웹

1. DuckDNS의 `amenmoa-dev.duckdns.org` A 레코드를 Pi 5가 연결된 공인 IPv4로 설정합니다. Traefik의 HTTP 80은 Let’s Encrypt HTTP-01 검증에 쓰이고, 앱 접속은 HTTPS 443을 사용합니다.
2. [AppProject](projects/amenmoa-project.yaml)의 `namespaceResourceWhitelist`에 `networking.k8s.io/Ingress`와 `cert-manager.io/Issuer`를 허용합니다. 이 파일은 애플리케이션의 Kustomize 경로 밖에 있으므로 Pi 5 클러스터에 먼저 적용합니다.

   ```sh
   kubectl --context="$dev_context" apply -f projects/amenmoa-project.yaml
   ```

3. [Ingress](workloads/amenmoa/overlays/dev/ingress.yaml)와 [Issuer](workloads/amenmoa/overlays/dev/issuer.yaml)를 [dev Kustomize 리소스](workloads/amenmoa/overlays/dev/kustomization.yaml)에 포함합니다. Traefik은 호스트의 HTTPS 트래픽을 `amenmoa-frontend:80`으로 전달합니다. 프런트 Nginx가 `/api/`를 백엔드에 프록시합니다. cert-manager는 `amenmoa-dev`의 `amenmoa-dev-letsencrypt` Issuer로 인증서를 발급해 `amenmoa-dev-tls` Secret에 저장합니다. [cert-manager Ingress 문서](https://cert-manager.io/docs/usage/ingress/)
4. GitOps `main`에 푸시한 뒤 Argo CD 동기화와 인증서 발급을 확인합니다.

   ```sh
   kubectl --context="$dev_context" -n amenmoa-dev get ingress,issuer,certificate
   curl -I https://amenmoa-dev.duckdns.org/
   curl -i https://amenmoa-dev.duckdns.org/api/v1/me
   ```

   첫 요청은 웹 페이지를 열고, 두 번째 요청은 Bearer 토큰이 없으므로 HTTP 401을 반환합니다.
5. 서울 Supabase의 **Authentication → URL Configuration**에서 `https://amenmoa-dev.duckdns.org`를 **Site URL**로 사용하고 정확한 접속 주소를 **Redirect URLs**에 추가합니다. Site URL은 앱에서 별도 주소를 전달하지 않았을 때 인증 메일이 이동하는 기본 주소입니다. [Supabase 리디렉션 문서](https://supabase.com/docs/guides/auth/redirect-urls)

#### 클러스터 내부 배포 확인

```sh
kubectl --context="$dev_context" -n amenmoa-dev get deployments,services,pvc
kubectl --context="$dev_context" -n amenmoa-dev rollout status deployment/amenmoa-backend --timeout=5m
kubectl --context="$dev_context" -n amenmoa-dev rollout status deployment/amenmoa-frontend --timeout=5m
kubectl --context="$dev_context" -n amenmoa-dev port-forward svc/amenmoa-frontend 3000:80
```

브라우저에서 [아멘모아 dev](http://localhost:3000)를 엽니다. 별도 터미널에서 토큰 없이 `/api/v1/me`를 호출했을 때 Spring Boot가 `401`을 반환하는지 확인할 수 있습니다.

```sh
curl -i http://localhost:3000/api/v1/me
```

### 아멘모아 dev 모바일 푸시

FCM 발송을 활성화하려면 Pi에서 서버용 서비스 계정 키 파일을 보호된 경로에 준비한다. 프로젝트 ID와 파일을 한 Secret에 함께 넣고, 변경 시 백엔드를 재시작한다. Secret이 없으면 발송하지 않는다. 앱에는 서버 키를 넣지 않는다.

```bash
kubectl -n amenmoa-dev create secret generic amenmoa-dev-fcm \
  --from-literal=FCM_PROJECT_ID="${FCM_PROJECT_ID:?}" \
  --from-file=service-account.json="${FCM_KEY_FILE:?}" \
  --dry-run=client -o yaml | kubectl apply --server-side -f -
kubectl -n amenmoa-dev rollout restart deployment/amenmoa-backend
kubectl -n amenmoa-dev rollout status deployment/amenmoa-backend
```
