#!/usr/bin/env bash
# One command: pull upstream, rebuild, deploy to bp.
#   deploy/bp/deploy.sh            merge upstream/main, build, install, restart
#   NO_PULL=1 deploy/bp/deploy.sh  skip the upstream merge
# sudo on bp needs a password. Either type it when asked, or put it in a file
# and pass BP_SUDO_PASS_FILE=/path/to/file (the file is read, never copied).
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo"
BP="${BP:-ac@bp}"

if [ "${NO_PULL:-0}" != 1 ]; then
  git fetch upstream --tags
  git merge --no-edit upstream/main
  git push origin HEAD || echo "warning: push to origin failed" >&2
fi

"$repo/deploy/bp/build.sh" "$repo/dist/bp/cli-proxy-api"

stage=/tmp/cliproxyapi-deploy
ssh "$BP" "rm -rf $stage && mkdir -p $stage"
scp -q "$repo/dist/bp/cli-proxy-api" "$repo"/deploy/bp/*.service "$repo"/deploy/bp/*.timer \
  "$repo"/deploy/bp/*.mount "$repo"/deploy/bp/config.example.yaml "$repo"/deploy/bp/resolv.conf \
  "$repo"/deploy/bp/install-on-bp.sh "$repo"/deploy/bp/login-on-bp.sh "$BP:$stage/"

if [ -n "${BP_SUDO_PASS_FILE:-}" ]; then
  { cat "$BP_SUDO_PASS_FILE"; echo; } | ssh "$BP" "sudo -S -p '' bash $stage/install-on-bp.sh $stage"
else
  ssh -t "$BP" "sudo bash $stage/install-on-bp.sh $stage"
fi
ssh "$BP" "rm -rf $stage"

# Health check over Tailscale (401 without a key = up).
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 http://bp.tail22639f.ts.net:8317/v1/models || true)"
echo "proxy answers HTTP $code"
