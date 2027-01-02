#!/usr/bin/env bash
set +x
set -euo pipefail
cd "$(dirname "$0")"
k() { kubectl -n argocd "$@"; }
[[ $(kubectl get node nhs0912-pi5 -o name) == node/nhs0912-pi5 ]]
[[ $(k get application amenmoa-dev -o jsonpath='{.spec.source.path}') == workloads/amenmoa/overlays/dev ]]
k get deployment argocd-notifications-controller -o name
k get secret argocd-notifications-secret -o name
k patch configmap argocd-notifications-cm --type merge --patch-file notifications.yaml --dry-run=server -o name
read -rs -p 'moa-gitops GitHub fine-grained token: ' token </dev/tty
echo
[[ "$token" =~ ^github_pat_[A-Za-z0-9_]+$ ]] || exit 1
printf '{"stringData":{"amenmoa-status-token":"%s"}}' "$token" |
  k patch secret argocd-notifications-secret --type merge --patch-file /dev/stdin -o name
unset token
k patch configmap argocd-notifications-cm --type merge --patch-file notifications.yaml -o name
k annotate application amenmoa-dev --overwrite 'notifications.argoproj.io/subscribe.amenmoa-dev-status.amenmoa-status='
k get application amenmoa-dev -o custom-columns=REVISION:.status.sync.revision,SYNC:.status.sync.status,HEALTH:.status.health.status
