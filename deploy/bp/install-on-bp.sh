#!/usr/bin/env bash
# Runs ON bp as root (deploy.sh calls it). Idempotent.
#   install-on-bp.sh <dir with cli-proxy-api + unit files>
set -euo pipefail
src="${1:?source dir}"
LOG_IMG_SIZE="${LOG_IMG_SIZE:-4G}"
svc=cliproxyapi
data=/var/lib/cliproxyapi
img=/var/lib/cliproxyapi-logs.img

id "$svc" >/dev/null 2>&1 || useradd --system --home-dir "$data" --shell /usr/sbin/nologin "$svc"
install -d -o "$svc" -g "$svc" -m 0750 "$data" "$data/auths"
install -d -m 0755 "$data/logs"

# Fixed-size log volume = hard size limit on the SD card.
if [ ! -f "$img" ]; then
  fallocate -l "$LOG_IMG_SIZE" "$img"
  chmod 600 "$img"
  mkfs.ext4 -q -m 0 -L cpa-logs "$img"
fi
install -d -m 0755 /etc/cliproxyapi
install -m 0644 "$src/resolv.conf" /etc/cliproxyapi/resolv.conf
install -m 0644 "$src/var-lib-cliproxyapi-logs.mount" /etc/systemd/system/
install -m 0644 "$src/cliproxyapi.service" "$src/cliproxyapi-logcompress.service" "$src/cliproxyapi-logcompress.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now var-lib-cliproxyapi-logs.mount
chown "$svc:$svc" "$data/logs"; chmod 0750 "$data/logs"

# Config: created once. The proxy key is generated here and never leaves bp
# except via the person who reads it from the config.
if [ ! -f "$data/config.yaml" ]; then
  key="${PROXY_KEY:-cpa-$(head -c 24 /dev/urandom | base64 | tr -d '/+=' )}"
  tsip="$(ip -4 addr show dev tailscale0 | awk '/inet /{sub("/.*","",$2); print $2; exit}')"
  [ -n "$tsip" ] || { echo "no tailscale IP" >&2; exit 1; }
  mkey="${MGMT_KEY:-mgmt-$(head -c 24 /dev/urandom | base64 | tr -d '/+=' )}"
  sed -e "s|__TAILSCALE_IP__|$tsip|" -e "s|__PROXY_KEY__|$key|" -e "s|__MGMT_KEY__|$mkey|" "$src/config.example.yaml" >"$data/config.yaml"
  echo "management key: $mkey (shown once; the proxy stores only its hash)"
  chown "$svc:$svc" "$data/config.yaml"; chmod 0600 "$data/config.yaml"
  echo "created $data/config.yaml"
fi

install -d -m 0755 /opt/cliproxyapi
install -m 0755 "$src/cli-proxy-api" /opt/cliproxyapi/cli-proxy-api.new
mv -f /opt/cliproxyapi/cli-proxy-api.new /opt/cliproxyapi/cli-proxy-api
install -m 0755 "$src/login-on-bp.sh" /opt/cliproxyapi/login-on-bp.sh

systemctl enable cliproxyapi.service cliproxyapi-logcompress.timer
systemctl restart cliproxyapi.service
systemctl start cliproxyapi-logcompress.timer
sleep 3
systemctl --no-pager --lines=5 status cliproxyapi.service | head -12
