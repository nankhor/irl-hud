#!/usr/bin/env bash
# Deploy IRL HUD on this server with HTTPS.
#
#   sudo bash deploy.sh                 -> https://irlhud.<your-ip-with-dashes>.sslip.io
#   sudo bash deploy.sh hud.example.com -> your own domain (its DNS must point at this server)
#
# Uses Caddy (installed if no web server is running yet) or the nginx that is
# already running. It never edits an existing site: it only adds a new one
# for the IRL HUD hostname, and backs up any config it touches.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEBROOT=/var/www/irl-hud

[ "$(id -u)" -eq 0 ] || { echo "Run this as root: sudo bash $0 $*"; exit 1; }
command -v apt-get >/dev/null || { echo "This script expects Ubuntu/Debian (apt-get)."; exit 1; }

IP="$(curl -4 -fsS --max-time 5 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')"
HOST="${1:-irlhud.${IP//./-}.sslip.io}"
STAMP="$(date +%Y%m%d-%H%M%S)"

echo "==> Copying the app to $WEBROOT"
mkdir -p "$WEBROOT"
cp -r "$HERE/index.html" "$HERE/sw.js" "$HERE/manifest.webmanifest" "$HERE/icons" "$WEBROOT/"
chmod -R a+rX "$WEBROOT"

# Which program owns a TCP port (empty when the port is free).
owner() { ss -ltnpH "( sport = :$1 )" 2>/dev/null | sed -n 's/.*users:(("\([^"]*\)".*/\1/p' | head -n1; }
P80="$(owner 80)"; P443="$(owner 443)"
echo "==> Port 80: ${P80:-free} | port 443: ${P443:-free}"

open_firewall() {
  if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then
    ufw allow 80/tcp >/dev/null && ufw allow 443/tcp >/dev/null && echo "==> Opened ports 80 and 443 in ufw"
  fi
}

caddy_site() {
  cat <<EOF

# IRL HUD (added by deploy.sh on $STAMP)
$HOST {
	root * $WEBROOT
	encode zstd gzip
	@fresh path / /index.html /sw.js /manifest.webmanifest
	header @fresh Cache-Control "no-cache"
	file_server
}
EOF
}

nginx_site() {
  cat <<EOF
# IRL HUD (added by deploy.sh on $STAMP)
server {
    listen 80;
    listen [::]:80;
    server_name $HOST;
    root $WEBROOT;
    index index.html;
    location = /sw.js { add_header Cache-Control "no-cache"; }
    location = /index.html { add_header Cache-Control "no-cache"; }
    location / { try_files \$uri \$uri/ /index.html; }
}
EOF
}

install_caddy() {
  echo "==> Installing Caddy"
  apt-get update -qq
  apt-get install -y -qq debian-keyring debian-archive-keyring apt-transport-https curl gnupg >/dev/null
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -qq
  apt-get install -y -qq caddy >/dev/null
}

if [ -z "$P80$P443" ]; then
  # Nothing is serving the web yet: install Caddy with only the IRL HUD site.
  command -v caddy >/dev/null || install_caddy
  CF=/etc/caddy/Caddyfile
  [ -f "$CF" ] && cp "$CF" "$CF.bak-$STAMP"
  caddy_site > "$CF"
  caddy validate --config "$CF" --adapter caddyfile >/dev/null
  open_firewall
  systemctl enable --now caddy >/dev/null
  systemctl reload caddy

elif [ "$P80" = caddy ] || [ "$P443" = caddy ]; then
  CF=/etc/caddy/Caddyfile
  if ! systemctl is-active --quiet caddy || [ ! -f "$CF" ]; then
    echo "Caddy is running, but not as the standard service with $CF."
    echo "Add this site to the Caddyfile that Caddy uses, then reload it:"
    caddy_site
    exit 2
  fi
  if grep -qF "$HOST {" "$CF"; then
    echo "==> $HOST is already in $CF, leaving it as it is"
  else
    cp "$CF" "$CF.bak-$STAMP"
    caddy_site >> "$CF"
    if ! caddy validate --config "$CF" --adapter caddyfile >/dev/null 2>&1; then
      cp "$CF.bak-$STAMP" "$CF"
      echo "The new Caddyfile did not validate, so it was put back as it was. Nothing changed."
      exit 3
    fi
  fi
  open_firewall
  systemctl reload caddy

elif [ "$P80" = nginx ] || [ "$P443" = nginx ]; then
  if [ -d /etc/nginx/sites-available ]; then
    nginx_site > /etc/nginx/sites-available/irl-hud
    ln -sf /etc/nginx/sites-available/irl-hud /etc/nginx/sites-enabled/irl-hud
    SITE=/etc/nginx/sites-enabled/irl-hud
  else
    nginx_site > /etc/nginx/conf.d/irl-hud.conf
    SITE=/etc/nginx/conf.d/irl-hud.conf
  fi
  if ! nginx -t >/dev/null 2>&1; then
    rm -f "$SITE"
    echo "nginx did not accept the new site, so it was removed again. Nothing changed."
    exit 3
  fi
  systemctl reload nginx
  open_firewall
  echo "==> Getting an HTTPS certificate"
  apt-get install -y -qq certbot python3-certbot-nginx >/dev/null
  certbot --nginx -d "$HOST" --non-interactive --agree-tos --register-unsafely-without-email --redirect

else
  echo "Ports 80/443 are used by '${P443:-$P80}', which this script doesn't know how to configure."
  echo "The app files are ready in $WEBROOT. Serve that folder over HTTPS with your setup."
  exit 2
fi

echo "==> Checking https://$HOST (the first certificate can take up to a minute)"
for _ in $(seq 1 20); do
  if curl -fsS -o /dev/null --max-time 5 "https://$HOST/"; then
    echo
    echo "IRL HUD is live: https://$HOST"
    echo "On your iPhone: open it in Safari, tap Share, then Add to Home Screen."
    exit 0
  fi
  sleep 3
done
echo "The site is set up but HTTPS didn't answer yet. Wait a minute and open https://$HOST"
echo "If it still fails, make sure ports 80 and 443 are allowed in the Hostinger firewall (hPanel > VPS > Security > Firewall)."
