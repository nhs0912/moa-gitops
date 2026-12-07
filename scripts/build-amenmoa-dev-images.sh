#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source_dir=$(dirname -- "$repo_dir")
backend_dir="$source_dir/amenmoa_back"
frontend_dir="$source_dir/amenmoa_front"
backend_revision=$(git -C "$backend_dir" rev-parse --verify HEAD)
frontend_revision=$(git -C "$frontend_dir" rev-parse --verify HEAD)

backend_image="docker.io/nhs0912/amenmoa-backend:dev-${backend_revision:0:12}"
frontend_image="docker.io/nhs0912/amenmoa-frontend:dev-${frontend_revision:0:12}"

build_dir=$(mktemp -d)
trap 'rm -rf -- "$build_dir"' EXIT
mkdir -p "$build_dir"/{backend,frontend,backend-image,frontend-image}

git -C "$backend_dir" archive "$backend_revision" | tar -x -C "$build_dir/backend"
git -C "$frontend_dir" archive "$frontend_revision" | tar -x -C "$build_dir/frontend"

(
    cd "$build_dir/backend"
    ./gradlew --no-daemon bootJar
)

(
    cd "$build_dir/frontend"
    flutter pub get --enforce-lockfile
    flutter_args=(build web --release --no-pub)
    if [[ -f config/auth.dev.json ]]; then
        flutter_args+=(--dart-define-from-file=config/auth.dev.json)
    fi
    flutter "${flutter_args[@]}"
)

cp "$build_dir/backend"/build/libs/*.jar "$build_dir/backend-image/app.jar"
cp -R "$build_dir/frontend/build/web" "$build_dir/frontend-image/web"
cp "$repo_dir/images/amenmoa/frontend.conf" "$build_dir/frontend-image/default.conf"

docker build -f "$repo_dir/images/amenmoa/backend.Dockerfile" -t "$backend_image" "$build_dir/backend-image"
docker build -f "$repo_dir/images/amenmoa/frontend.Dockerfile" -t "$frontend_image" "$build_dir/frontend-image"

printf '%s\n' "$backend_image" "$frontend_image"
