#!/usr/bin/env bash
set -euo pipefail

component=${1:?Expected backend or frontend}
source_commit=${2:?Expected the source commit SHA}
case "$component" in
  backend) source_repo=amenmoa_back ;;
  frontend) source_repo=amenmoa_front ;;
  *) echo "Unknown AmenMoa component: $component" >&2; exit 1 ;;
esac
if [[ ! "$source_commit" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Expected a full source commit SHA." >&2
  exit 1
fi

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo_dir"
overlay=workloads/amenmoa/overlays/dev
config="$overlay/kustomization.yaml"
export IMAGE_NAME="amenmoa-$component"
export IMAGE_TAG="dev-${source_commit:0:12}"

for attempt in 1 2 3; do
  git fetch --no-tags origin refs/heads/main
  git switch --detach FETCH_HEAD

  # A rerun of an older build must not roll back a newer dev commit.
  dev_commit=$(git ls-remote --exit-code "https://github.com/nhs0912/$source_repo.git" refs/heads/dev | cut -f1)
  if [[ "$dev_commit" != "$source_commit" ]]; then
    printf 'Skipping superseded %s commit %s.\n' "$component" "$source_commit"
    exit 0
  fi

  tag_query='.images[] | select(.name == strenv(IMAGE_NAME)) | .newTag'
  current_tag=$(yq -e "$tag_query" "$config")
  if [[ ! "$current_tag" =~ ^dev-[0-9a-f]{12}$ ]]; then
    echo "Expected exactly one dev image tag for $IMAGE_NAME in $config." >&2
    exit 1
  fi
  if [[ "$current_tag" == "$IMAGE_TAG" ]]; then
    printf '%s is already set to %s.\n' "$IMAGE_NAME" "$IMAGE_TAG"
    exit 0
  fi

  tag_line=$(yq -e "$tag_query | line" "$config")
  sed "${tag_line}s/$current_tag/$IMAGE_TAG/" "$config" > "$config.tmp"
  mv "$config.tmp" "$config"
  test "$(yq -e "$tag_query" "$config")" = "$IMAGE_TAG"
  kubectl kustomize "$overlay" >/dev/null
  git add -- "$config"
  git -c user.name='github-actions[bot]' \
      -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
      commit -m "deploy(dev): $IMAGE_NAME $IMAGE_TAG"

  # Another component may have advanced main while this job was preparing its change.
  if git push origin HEAD:refs/heads/main; then
    exit 0
  fi
  printf 'Push attempt %s did not succeed.\n' "$attempt" >&2
done

echo "Could not update the dev overlay on main." >&2
exit 1
