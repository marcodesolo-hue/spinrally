#!/bin/bash
# Publish a snapshot of main to the public GitHub repo (origin/main), without:
#   references/       Ping Pong Fury screenshots (not ours to publish)
#   docs/inspection/  test captures, some of which embed those screenshots
# Each run adds one commit on the local `public` branch on top of the previous one, then pushes it.
# Usage: tools/publish_public.sh ["message"]
set -euo pipefail
cd "$(dirname "$0")/.."
msg="${1:-Snapshot of $(git rev-parse --short main)}"
export GIT_INDEX_FILE="$(git rev-parse --git-dir)/public.index"
git read-tree main
git rm -r -q --cached --ignore-unmatch references docs/inspection
tree=$(git write-tree)
rm -f "$GIT_INDEX_FILE"
parent=$(git rev-parse -q --verify refs/heads/public || true)
if [ -n "$parent" ] && [ "$(git rev-parse "$parent^{tree}")" = "$tree" ]; then
  echo "public is up to date"; exit 0
fi
commit=$(git commit-tree "$tree" ${parent:+-p "$parent"} -m "$msg")
git update-ref refs/heads/public "$commit"
git push origin public:main
