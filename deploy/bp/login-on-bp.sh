#!/usr/bin/env bash
# Runs ON bp as root. Starts a headless upstream login for the proxy.
#   sudo /opt/cliproxyapi/login-on-bp.sh claude|codex|antigravity
# It prints the login URL. You have 5 MINUTES (fixed in the code) from here:
#  1. Open the URL in a browser on any machine and sign in
#     (Claude: the same account that Claude Code uses).
#  2. The browser then fails to load http://localhost:<port>/callback?code=...
#     Copy that full URL.
#  3. On bp (as any user) deliver it to the waiting login: replace
#     "http://localhost:" with "http://127.0.0.1:" and curl it, e.g.
#       curl "http://127.0.0.1:54545/callback?code=...&state=..."
#     Claude: 54545/callback, Codex: 1455/auth/callback,
#     Antigravity (Google, for Gemini): 51121/oauth-callback.
# The token is saved in /var/lib/cliproxyapi/auths; the running proxy picks it up.
set -euo pipefail
kind="${1:-claude}"
log=/var/lib/cliproxyapi/login.log
systemctl stop cpa-login.service 2>/dev/null || true
systemctl reset-failed cpa-login.service 2>/dev/null || true
: >"$log"; chown cliproxyapi:cliproxyapi "$log"
systemd-run --unit=cpa-login --collect \
  -p User=cliproxyapi -p Group=cliproxyapi \
  -p WorkingDirectory=/var/lib/cliproxyapi \
  -p Environment=WRITABLE_PATH=/var/lib/cliproxyapi -p Environment=HOME=/var/lib/cliproxyapi \
  -p BindReadOnlyPaths=/etc/cliproxyapi/resolv.conf:/etc/resolv.conf \
  -p StandardInput=null -p StandardOutput=append:"$log" -p StandardError=append:"$log" \
  -p RuntimeMaxSec=900 -p MemoryMax=200M \
  /opt/cliproxyapi/cli-proxy-api --config /var/lib/cliproxyapi/config.yaml "--${kind}-login" --no-browser
for i in $(seq 1 20); do grep -q 'https://' "$log" && break; sleep 1; done
grep -Eo 'https://[^ ]+' "$log" | head -1
