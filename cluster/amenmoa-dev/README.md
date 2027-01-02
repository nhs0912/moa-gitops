# 아멘모아 dev 배포 결과

Pi에서만 실행한다. GitHub Settings → Developer settings → Personal access tokens → Fine-grained tokens 에서 nhs0912/moa-gitops 한 곳만 선택하고 Commit statuses 읽기 및 쓰기 권한을 부여한다. 만료 전에 새 토큰으로 스크립트를 재실행한다. 기존 알림 ConfigMap과 Secret에 전용 키만 병합한다.

```sh
bash cluster/amenmoa-dev/enable-status.sh
```

출력된 GitOps SHA의 GitHub 상태 argocd/amenmoa-dev를 확인한다. Synced 및 Healthy 상태에서 성공을 보고한다. GitHub로 파드 로그나 Secret을 보내지 않는다. 컨트롤러에서 api.github.com으로 HTTPS 통신이 필요하다. Application을 교체하면 구독을 다시 등록한다.

## 해제

```sh
kubectl -n argocd annotate application amenmoa-dev notifications.argoproj.io/subscribe.amenmoa-dev-status.amenmoa-status-
kubectl -n argocd patch secret argocd-notifications-secret --type=merge -p '{"data":{"amenmoa-status-token":null}}'
kubectl -n argocd patch configmap argocd-notifications-cm --type=merge -p '{"data":{"service.webhook.amenmoa-status":null,"trigger.amenmoa-dev-status":null,"template.amenmoa-pending":null,"template.amenmoa-success":null,"template.amenmoa-failure":null}}'
```

GitHub에서도 토큰을 폐기한다.
