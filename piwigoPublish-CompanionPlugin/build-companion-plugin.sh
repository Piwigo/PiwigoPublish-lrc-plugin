#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_PARENT="$ROOT_DIR"
PLUGIN_NAME="piwigoPublish-lrc-plugin"
DIST_DIR="$ROOT_DIR/dist"

if [[ ! -d "$PLUGIN_PARENT/$PLUGIN_NAME" ]]; then
  echo "Companion plugin directory not found: $PLUGIN_PARENT/$PLUGIN_NAME" >&2
  exit 1
fi
if ! command -v zip >/dev/null 2>&1; then
  echo "zip is required to build the companion plugin." >&2
  exit 1
fi

mkdir -p "$DIST_DIR"
TEMP_DIR="$(mktemp -d "$DIST_DIR/.companion-build.XXXXXX")"
trap 'rm -f "$TEMP_DIR/archive.zip"; rmdir "$TEMP_DIR"' EXIT

(
  cd "$PLUGIN_PARENT"
  zip -rq "$TEMP_DIR/archive.zip" "$PLUGIN_NAME" \
    -x '*/.DS_Store' '*/__MACOSX/*' '*/.git/*'
)
mv -f "$TEMP_DIR/archive.zip" "$DIST_DIR/$PLUGIN_NAME.zip"
echo "Created $DIST_DIR/$PLUGIN_NAME.zip"
