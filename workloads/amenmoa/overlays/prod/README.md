# 아멘모아 운영 클러스터

운영 전용 클러스터의 Argo CD에서만 수동 동기화한다. 현재 공개 호스트는 dev가 제공한다. 같은 Ingress 컨트롤러에 두 환경을 등록하면 기존 트래픽이 섞일 수 있다. DNS 전환 전에는 운영 전용 LoadBalancer와 별도 검증 도메인 또는 로컬 호스트 매핑으로 확인한다. HTTP-01 인증은 공개 도메인이 해당 클러스터를 가리켜야 한다. 무중단 전환에는 사전에 DNS-01 인증서나 기존 유효한 인증서를 안전하게 준비한다.

## 최초 배포

1. Kubernetes에 Traefik(web, websecure), cert-manager, Argo CD를 설치하고 노드 2대 이상과 롤링 업데이트 여유 자원을 확보한다. 외부 DB·Redis 방화벽에는 운영 워크로드의 출구만 허용한다.
2. 저장소 루트에서 다음 명령으로 프로젝트와 네임스페이스를 준비한다. 별도 서비스의 Application이 같은 파일에 있으므로 이름으로 선별한다. yq v4를 사용한다.

```sh
kubectl config current-context
kubectl apply -f projects/amenmoa-prod-project.yaml
kubectl apply -f workloads/amenmoa/overlays/prod/namespace.yaml
kubectl kustomize workloads/amenmoa/overlays/prod > /tmp/amenmoa-prod.yaml
kubectl apply --dry-run=server -f /tmp/amenmoa-prod.yaml
yq 'select(.metadata.name == "amenmoa-prod")' apps/prod/application.yaml | kubectl apply -f -
```

3. 아래 Secret을 운영 비밀 관리 도구에서 주입한다. Git에 평문이나 base64 값을 저장하지 않는다. 다음 항목의 이름이 ConfigMap 설정을 덮어쓰지 않게 한다.

## Secret 및 콘솔 체크리스트

- [ ] 네임스페이스 `amenmoa-prod`의 필수 Secret `amenmoa-prod-secrets`에 `DB_URL`, `DB_USERNAME`, `DB_PASSWORD`를 설정한다. 관리형 MySQL 8.4의 전용 스키마와 Flyway 권한을 준비하고 JDBC 옵션 `sslMode=VERIFY_IDENTITY&connectionTimeZone=UTC` 및 JVM의 CA 신뢰를 확인한다.
- [ ] 같은 Secret의 `AUTH_REDIS_URL`에는 전용 관리형 Redis의 `rediss://user:encoded-password@host:port`를 지정한다. 모든 레플리카에 동일한 엔드포인트를 주입하고 인증용 키와 채널 `amenmoa:live-room:v1`의 PUBLISH/SUBSCRIBE 권한을 검증한다. Pub/Sub은 DB 번호로 격리되지 않으므로 dev와 인스턴스를 분리한다.
- [ ] 같은 Secret의 `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_SECRET_KEY`, `AUTH_JWT_SECRET`을 설정한다. JWT 키는 무작위 32바이트 이상으로 생성한다. 앱의 프로젝트 URL 및 공개 키와 일치하는지 확인한다. 서버 전용 키를 Flutter 빌드에 넣지 않는다.
- [ ] 필요 시 `amenmoa-prod-integrations`에 `AMENMOA_RESEND_API_KEY`, `AMENMOA_CONTACT_EMAIL_FROM`을 넣는다. 사진 서비스를 활성화하려면 `MEDIA_ENABLED=true`, `MEDIA_NAMESPACE`, `MEDIA_BUCKET`, `OCI_ACCESS_KEY`, `OCI_SECRET_KEY`를 함께 지정한다. 기존 사진 이관은 별도 작업으로 수행한다.
- [ ] 푸시 활성화 시 `amenmoa-prod-integrations.FCM_PROJECT_ID`와 파일 Secret `amenmoa-prod-fcm`의 `service-account.json`을 함께 준비한다. GOOGLE_APPLICATION_CREDENTIALS 경로는 패치에서 설정한다. Firebase에 APNs Key ID, Team ID와 .p8 키를 등록한다. 변경 후 백엔드를 롤링 재시작한다.
- [ ] Apple 로그인 Services ID, Team ID, Key ID, .p8로 생성한 OAuth secret을 Supabase Apple Provider에 설정하고 만료 전에 갱신한다. Apple Return URL은 해당 프로젝트의 /auth/v1/callback, 앱 복귀 목록은 https://app.amenmoa.com/ 및 com.amenmoa.app://auth/callback이다. Apple 키는 클러스터에 복제하지 않는다.
- [ ] 웹 이미지 빌드 시 `APPLE_TEAM_ID`와 `ANDROID_SHA256_CERT_FINGERPRINTS`에 실제 서명 정보를 주입한다. 두 호스트의 /.well-known 파일이 JSON이며 비어 있지 않은지 검증한다.
- [ ] TLS Secret은 Issuer가 생성한다. 비공개 레지스트리를 사용하면 전용 imagePullSecret을 서비스 계정에 연결한다.

## 승격 및 복구

- 초기 이미지는 dev 빌드에서 검증한 고정 커밋 태그다. dev 자동 배포는 이 오버레이를 변경하지 않는다. 운영 승인 시 세 이미지의 아키텍처와 인증 설정을 검증하고 승인된 태그 또는 digest로 고정한다. 관리자 이미지의 API 대상도 확인한다.
- Argo CD에서 amenmoa-prod의 diff만 검토하고 수동 sync한다. 세 Deployment의 가용 복제본, PDB, 읽기 가능 상태, Flyway 성공과 Redis 연결을 확인한다. 회고 알림은 기본 OFF다.
- www의 /invite/ 및 /pray/, app의 /invite/, 두 호스트의 /.well-known/ 및 인증된 /api/v1/prayer-feed/rooms/{id}/stream을 검증한다. SSE는 curl -N과 Bearer 인증 헤더로 확인한다. 프록시와 LB의 유휴 시간 제한은 15초 하트비트보다 길게 둔다. 중간 이벤트는 병합되며 재접속은 최신 스냅샷으로 복구한다.
- DNS는 최종 점검 후 전환한다. 문제가 발생하면 이전 라우팅과 호환 이미지로 복귀한다. 데이터 이관 후 쓰기가 발생했다면 쓰기 중지 및 변경분 동기화를 먼저 수행한다.

## 관리형 MySQL 백업 및 이관

- [ ] 매일 자동 스냅샷, 암호화, 35일 보관, binlog 기반 시점 복구와 별도 리전 복사본을 구성한다. 백업 실패 및 최신 복구 가능 시각 지연 경보를 담당자에게 보낸다.
- [ ] 이관 및 스키마 배포 전 수동 스냅샷을 생성한다. 월 1회 격리된 인스턴스에 복원하여 스키마 이력, 기도 기록 건수, 읽기 무결성 및 실제 복구 시간을 기록한다.
- [ ] 비상 복원 시 쓰기를 차단하고 새 인스턴스에 복원한 후 검증한다. DB_URL을 교체하고 백엔드 롤링 재시작 및 읽기 검증 뒤 쓰기를 재개한다.
- 임시 인클러스터 구성이 필요하면 별도 네임스페이스에서 스토리지 및 백업을 준비하고 DB_URL과 AUTH_REDIS_URL을 전환한다. dev PVC를 공유하지 않는다. 관리형 서비스로 복귀하기 전에 쓰기를 중단하고 최종 덤프·복원 및 건수 대조를 수행한다.
