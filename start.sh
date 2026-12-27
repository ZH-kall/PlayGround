#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
[[ "$PORT" =~ ^[0-9]+$ ]] && (( PORT > 0 && PORT < 65536 )) || { echo "PORT must be between 1 and 65535." >&2; exit 1; }

# Keep each external setup/build command's elapsed time visible in app.log.
time_cmd() { /usr/bin/time -p "$@"; }

if [[ -f package.json ]]; then
  if [[ -f package-lock.json ]]; then
    time_cmd npm ci --no-audit --no-fund
  else
    time_cmd npm install --no-audit --no-fund
  fi
  time_cmd npm run build --if-present
fi

BUILD_DIR="$PROJECT_DIR/dist"
time_cmd mkdir -p "$BUILD_DIR"
if [[ ! -f "$BUILD_DIR/index.html" || "$PROJECT_DIR/index.html" -nt "$BUILD_DIR/index.html" ]]; then
  [[ -f "$PROJECT_DIR/index.html" ]] || { echo 'No built dist/index.html or source index.html was found.' >&2; exit 1; }
  time_cmd cp "$PROJECT_DIR/index.html" "$BUILD_DIR/index.html"
fi
[[ -f "$BUILD_DIR/index.html" ]] || { echo 'Build output must contain index.html.' >&2; exit 1; }

METADATA_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
DEPLOYMENT_FILE="$METADATA_DIR/deployment-output.json"
time_cmd mkdir -p "$METADATA_DIR"
time_cmd node -e 'const fs=require("node:fs"); const path=require("node:path"); fs.writeFileSync(process.argv[1], JSON.stringify({project:path.resolve(process.argv[2]),directory:path.resolve(process.argv[3])})+"\n")' "$DEPLOYMENT_FILE" "$PROJECT_DIR" "$BUILD_DIR"

# The static game has no install-time dependencies; Three.js and fonts are loaded by its HTML.
echo "Serving $BUILD_DIR on port $PORT"
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
