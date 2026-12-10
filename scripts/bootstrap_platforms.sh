#!/usr/bin/env bash
set -euo pipefail

command -v flutter >/dev/null 2>&1 || {
  echo "Flutter SDK 3.27+ is required." >&2
  exit 1
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT

flutter create \
  --platforms=android,windows \
  --project-name supermarket_erp \
  --org com.kasheri.erp \
  --no-pub \
  "$TEMP_DIR/project"

cp -R "$TEMP_DIR/project/android" "$ROOT_DIR/"
cp -R "$TEMP_DIR/project/windows" "$ROOT_DIR/"

echo "Generated Android and Windows Flutter platform runners."
echo "Next: flutter pub get && flutter test"
