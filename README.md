# moa-gitops

## 아멘모아 dev

아멘모아 dev는 `amenmoa-dev` 네임스페이스에서 Spring Boot API, Flutter 웹, MySQL 8.4, Redis 7.4를 실행합니다. MySQL은 5Gi, Redis는 1Gi PVC를 사용합니다. Flutter 웹은 현재 Supabase 인증을 사용합니다. 같은 주소의 `/api/` 경로는 Spring Boot로 전달됩니다.

### Kustomize 구조

`workloads/amenmoa/base`에 프런트엔드와 백엔드의 공통 Deployment, Service, 헬스 체크 설정을 둡니다. `workloads/amenmoa/overlays/dev`는 dev 네임스페이스, 이미지 태그, Spring 프로필, DB·Redis 연결과 Secret 참조를 정의하고 dev용 MySQL과 Redis를 배포합니다.

stg나 prod를 추가할 때는 새 overlay에서 `../../base`를 참조하고 해당 환경의 네임스페이스, 이미지 태그, Spring 프로필, DB·Redis 연결과 Secret 참조를 지정합니다. Argo CD Application과 AppProject의 배포 대상도 해당 환경에 맞게 등록합니다.

### GitHub Actions 자동 배포

`amenmoa_back` 또는 `amenmoa_front`의 `dev`에 푸시하면 GitHub Actions가 소스를 검사하고 빌드합니다. 공통 워크플로가 Docker Hub에 `linux/arm64` 이미지를 게시하고, 해당 서비스의 `newTag`만 이 저장소의 `main`에 갱신합니다. Argo CD는 이 커밋을 읽어 pi5의 `amenmoa-dev`에 동기화합니다.

두 소스 저장소의 **Settings → Secrets and variables → Actions → Repository secrets**에서 배포 인증을 관리합니다.

| 시크릿 | 값 |
| --- | --- |
| `DOCKERHUB_TOKEN` | `nhs0912`의 `amenmoa-backend`, `amenmoa-frontend` 이미지 저장소에 게시할 수 있는 Docker Hub 액세스 토큰 |
| `MOA_GITOPS_SSH_KEY` | `nhs0912/moa-gitops`에 등록된 쓰기 가능한 전용 Deploy Key의 개인키 |

Docker Hub에 위 이미지 저장소를 준비합니다. 공개 저장소는 pi5에서 바로 가져올 수 있고, 비공개 저장소를 쓰려면 클러스터에 이미지 가져오기 인증을 구성합니다. Deploy Key를 교체할 때는 새 공개키를 GitOps 저장소의 **Settings → Deploy keys**에 쓰기 권한으로 등록하고, 해당 소스 저장소의 시크릿을 갱신합니다.

시크릿을 추가한 뒤 각 저장소의 최신 `dev` Actions 실행을 전체 재실행하거나 새 커밋을 푸시합니다. Actions의 **Update the dev overlay** 단계와 Argo CD의 `amenmoa-dev` 동기화 상태를 확인합니다.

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

```sh
kubectl --context="$dev_context" -n amenmoa-dev get deployments,services,pvc
kubectl --context="$dev_context" -n amenmoa-dev rollout status deployment/amenmoa-backend --timeout=5m
kubectl --context="$dev_context" -n amenmoa-dev rollout status deployment/amenmoa-frontend --timeout=5m
kubectl --context="$dev_context" -n amenmoa-dev port-forward svc/amenmoa-frontend 3000:80
```

브라우저에서 [아멘모아 dev](http://localhost:3000)를 엽니다. 별도 터미널에서 API 라우팅을 확인할 수 있습니다.

```sh
curl --fail-with-body http://localhost:3000/api/v1/auth/email-availability \
  -H 'Content-Type: application/json' \
  -d '{"email":"dev-check@example.com"}'
```
