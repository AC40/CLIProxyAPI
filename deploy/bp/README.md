# CLIProxyAPI on bp

This branch (`bp-deploy` in `AC40/CLIProxyAPI`) runs CLIProxyAPI as a logging
proxy for Claude Code on **bp**. bp is a first-model Banana Pi: ARMv7 (32-bit),
960 MB RAM, Armbian. Pi-hole is the main service on bp. The proxy has lower
priority and is reachable only over Tailscale: `http://bp.tail22639f.ts.net:8317`.

## Redeploy (one command)

On burst (or any Linux x86_64 box with Go under `~/.local/go*/` and SSH to `ac@bp`):

```sh
deploy/bp/deploy.sh
```

The script does these steps:

1. It merges `upstream/main` into this branch and pushes to the fork.
2. It refreshes the model catalog and cross-compiles for ARMv7.
3. It copies the binary and the unit files to bp, installs them and restarts the service.

sudo on bp needs a password. Type it when the script asks, or use
`BP_SUDO_PASS_FILE=/path/to/file deploy/bp/deploy.sh`. Use `NO_PULL=1` to skip
the upstream merge.

## Files

| File | Installed as | Purpose |
|---|---|---|
| `build.sh` | — | Cross-compiles (`GOARCH=arm GOARM=7 CGO_ENABLED=0`, the same as upstream's `no-plugin` builds) and applies `patches/`. |
| `patches/moego-*.patch` | — | Fix for 32-bit targets (see below). |
| `cliproxyapi.service` | `/etc/systemd/system/` | The proxy service, with resource limits. |
| `var-lib-cliproxyapi-logs.mount` | `/etc/systemd/system/` | Fixed-size log volume. |
| `cliproxyapi-logcompress.{service,timer}` | `/etc/systemd/system/` | Compresses finished request logs every 15 minutes. |
| `config.example.yaml` | `/var/lib/cliproxyapi/config.yaml` | Created once. `install-on-bp.sh` fills in the Tailscale IP, a random client key and a random management key. |
| `resolv.conf` | `/etc/cliproxyapi/resolv.conf` | DNS for the proxy only (Pi-hole). |
| `install-on-bp.sh` | — | Runs on bp as root. Idempotent. |
| `login-on-bp.sh` | `/opt/cliproxyapi/` | Headless upstream login. |

The config contains the client key, so it stays on bp only (`/var/lib/cliproxyapi/config.yaml`, mode 600).
It is never committed.

## Dashboard

Open `http://bp.tail22639f.ts.net:8317/management.html` and log in with the
management key. `install-on-bp.sh` prints the key once when it creates the
config. bp stores only a bcrypt hash of it, so a lost key must be replaced: put
a new plaintext `secret-key` into `/var/lib/cliproxyapi/config.yaml` and restart.
The dashboard is reachable over Tailscale only, the same as the proxy. Anyone with
the key can change the config and the logins. Usage statistics are kept in memory
and reset on restart. Panel auto-update is off (`disable-auto-update-panel: true`).

## Limits (Pi-hole and Tailscale come first)

`MemoryHigh=220M`, `MemoryMax=280M`, `MemorySwapMax=64M`, `GOMEMLIMIT=200MiB`,
`GOGC=50`, `OOMScoreAdjust=900`, `CPUWeight=20`, `Nice=10`, `IOWeight=10`,
idle IO class, `TasksMax=256`. The service runs as the system user
`cliproxyapi` and is sandboxed (`ProtectSystem=strict` and similar).
It binds to the Tailscale IP only. `ExecStartPre` waits up to 120 s for
`tailscale0` to get its IP, and `Restart=always` covers the rest.

## Request logs

- Location: `/var/lib/cliproxyapi/logs/`, one file per request, with the full
  request and response. `Authorization` and `x-api-key` are masked.
- **Hard limit:** the directory is a 4 GiB ext4 loop image
  (`/var/lib/cliproxyapi-logs.img`). The logs can never use more of the SD card.
- **Rotation:** `logs-max-total-size-mb: 3500`. Every minute, the proxy deletes
  the oldest `*.log` / `*.log.gz` files while the total is above 3.5 GB.
- **Compression:** the timer gzips `*.log` files older than 10 minutes
  (about 3x smaller).
- Read a log: `sudo zless /var/lib/cliproxyapi/logs/v1-messages-<time>-<id>.log.gz`

## Upstream login

The proxy does not forward the client's Claude login. In
`internal/runtime/executor/claude_executor*.go`, the upstream token always
comes from the stored credential (`claudeCreds` → `access_token`). The client's
`Authorization` header is only checked as a client key
(`internal/access/config_access/provider.go`). So the proxy needs its own login,
with the **same account** that Claude Code uses:

```sh
ssh ac@bp sudo /opt/cliproxyapi/login-on-bp.sh claude   # prints the URL; 5 minutes to finish
# open the URL, sign in, then copy the http://localhost:54545/callback?code=... URL from the browser
ssh ac@bp 'curl -s "http://127.0.0.1:54545/callback?code=...&state=..."'
```

The same flow works for `codex` (ChatGPT login, callback port 1455,
path `/auth/callback`) and `antigravity` (Google login for Gemini, port 51121,
path `/oauth-callback`). Replace `http://localhost:` with `http://127.0.0.1:`
in the pasted URL. Upstream removed the Gemini CLI login (commit `78ba8ba73`),
so Antigravity is the only Google login left.

## Fork patches

1. **moego 32-bit string headers** (`patches/moego-32bit-string-header.patch`,
   applied at build time; upstream files are unchanged). moego v0.1.0-alpha.5
   writes Go string headers with the length at byte offset 8. That is right on
   64-bit only. On 32-bit, decoded strings randomly come out empty: the model
   catalog fails with `claude[6] has empty id`, every model is
   `unknown provider`, and OAuth logins are saved with empty tokens. The bug
   can be reproduced on x86 with `GOARCH=386`.
2. **Unregistered models pass through** to the matching OAuth upstream
   (`internal/registry/model_passthrough.go`, plus small hooks in
   `internal/util/provider.go` and `sdk/cliproxy/auth/{conductor_selection,scheduler}.go`):
   `claude-*` → Claude, `gpt-*` / `o<digit>*` → Codex, `gemini-*` → Antigravity.
   New models work before the remote catalog lists them. The upstream rejects
   unknown IDs itself.

## bp DNS note

bp's own resolver (Tailscale MagicDNS, `100.100.100.100`) has no upstream on bp
and fails for public names. The proxy therefore bind-mounts its own
`resolv.conf` that points to Pi-hole (`127.0.0.1`), with `1.1.1.1` as fallback.
bp's system DNS is unchanged.

## Claude Code settings

Put this in `env` of `~/.claude/settings.json`, or test first with
`claude --settings <file>`:

```json
"env": {
  "ANTHROPIC_BASE_URL": "http://bp.tail22639f.ts.net:8317",
  "ANTHROPIC_CUSTOM_HEADERS": "x-api-key: <proxy key from bp config>"
}
```

Never set `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` or `apiKeyHelper`. Any of
them turns off the claude.ai connectors.
