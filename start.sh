#!/usr/bin/env bash
set -euo pipefail

mkdir -p /data/app /data/www /data/tailscale /etc/ssh /run/sshd /var/run/tailscale
[ ! -f /data/www/index.html ] && echo "ok" > /data/www/index.html

# Set password user rx & root dari env
USER_PASS="${TTYD_PASS:-${ROOT_PASSWORD:-root123}}"
echo "rx:${USER_PASS}" | chpasswd
echo "root:${ROOT_PASSWORD:-${TTYD_PASS:-root123}}" | chpasswd

cp -n /etc/skel/.bashrc /etc/skel/.profile /data/ 2>/dev/null || true
chown -R rx:rx /data
chown -R root:root /data/tailscale

# Jalankan project Node.js di /data/app (port 4567) atau fallback /data/www
if [ -f "/data/app/package.json" ]; then
  su -s /bin/bash -c "cd /data/app && [ ! -d node_modules ] && npm install --omit=dev; PORT=4567 npm start >/tmp/app.log 2>&1 &" rx
elif [ -f "/data/app/index.js" ]; then
  su -s /bin/bash -c "cd /data/app && PORT=4567 node index.js >/tmp/app.log 2>&1 &" rx
elif [ -f "/data/app/server.js" ]; then
  su -s /bin/bash -c "cd /data/app && PORT=4567 node server.js >/tmp/app.log 2>&1 &" rx
else
  su -s /bin/bash -c "caddy file-server --root /data/www --listen 127.0.0.1:4567 >/tmp/app.log 2>&1 &" rx
fi

# Jalankan SSH
ssh-keygen -A >/dev/null 2>&1 || true
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config
/usr/sbin/sshd

# Jalankan Caddy Reverse Proxy (7681 -> 4567)
cat << 'EOF' > /etc/caddy/Caddyfile
{
    admin off
}
:7681 {
    bind 0.0.0.0
    reverse_proxy 127.0.0.1:4567 {
        trusted_proxies private_ranges
        header_up X-Real-IP {client_ip}
        header_up X-Forwarded-For {client_ip}
    }
}
EOF
caddy run --config /etc/caddy/Caddyfile >/tmp/caddy-sys.log 2>&1 &

# Jalankan Tailscale
tailscaled --tun=userspace-networking --socks5-server=localhost:1055 --statedir=/data/tailscale >/tmp/t.log 2>&1 &
for i in $(seq 1 25); do [ -S /var/run/tailscale/tailscaled.sock ] && break; sleep 0.2; done

TS_HOST="${TS_HOSTNAME:-debian-docker}"
tailscale up --hostname="$TS_HOST" --authkey="${TS_AUTHKEY}"

# Ambil Public IP dengan validasi IPv4 bersih + layanan cadangan
PUBLIC_IP=$(curl -4fsSL --max-time 8 https://api.ipify.org 2>/dev/null | tr -d '[:space:]')
if ! [[ "$PUBLIC_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  PUBLIC_IP=$(curl -4fsSL --max-time 8 https://ifconfig.me 2>/dev/null | tr -d '[:space:]')
fi
if ! [[ "$PUBLIC_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  PUBLIC_IP=$(curl -4fsSL --max-time 8 https://icanhazip.com 2>/dev/null | tr -d '[:space:]')
fi
if ! [[ "$PUBLIC_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  PUBLIC_IP="N/A"
fi

TS_IP=$(tailscale ip -4 2>/dev/null | head -n1 || echo "N/A")
echo "[INFO] Public IP: $PUBLIC_IP | Tailscale IP: $TS_IP | Hostname: $TS_HOST"
echo "[READY] Semua layanan aktif dalam hitungan detik!"

# Jalankan custom script /data/init.sh paling terakhir sebelum PID 1 idle
if [ -f "/data/init.sh" ]; then
  echo "[INIT] Menjalankan /data/init.sh..."
  chmod +x /data/init.sh
  bash /data/init.sh || echo "[WARN] /data/init.sh selesai dengan kode error $?"
fi

exec tini -s -- tail -f /dev/null
