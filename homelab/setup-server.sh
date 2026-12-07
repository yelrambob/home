#!/usr/bin/env bash
# =============================================================================
# Home server setup for Ubuntu MATE (24.04 LTS or newer)
#
# What it does:
#   1. Updates the system and installs basics (SSH, AMD video drivers, tools)
#   2. Stops the machine from sleeping (it's a server now)
#   3. Installs Docker from Docker's official repo
#   4. Frees port 53 so Pi-hole can be your DNS server
#   5. Creates /srv/homelab and copies the config files
#   6. Installs Tailscale for remote access
#   7. Starts everything (VPN + qBittorrent only once a NordVPN key is set)
#
# Usage:  edit env.example first, then:  sudo ./setup-server.sh
# Safe to re-run: it skips steps that are already done and never
# overwrites your .env or MagicMirror config once they exist.
# =============================================================================
set -euo pipefail

STACK_DIR="/srv/homelab"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log()  { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*"; exit 1; }

# --- Preflight ---------------------------------------------------------------
[[ $EUID -eq 0 ]] || die "Run with sudo:  sudo ./setup-server.sh"
REAL_USER="${SUDO_USER:-root}"

# shellcheck source=/dev/null
. /etc/os-release
[[ "${ID}" == "ubuntu" || "${ID_LIKE:-}" == *ubuntu* ]] || die "This script is for Ubuntu / Ubuntu MATE."

for f in docker-compose.yml env.example magicmirror-config.js; do
  [[ -f "$SCRIPT_DIR/$f" ]] || die "Missing $f - keep all the files in the same folder as this script."
done

# --- 1. System update + basics ----------------------------------------------
log "Updating system packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get -y upgrade
apt-get -y install ca-certificates curl gnupg git openssl jq \
  openssh-server htop mesa-va-drivers vainfo
systemctl enable --now ssh

# --- 2. Never sleep ----------------------------------------------------------
log "Disabling sleep/suspend (desktop installs suspend when idle by default)"
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target >/dev/null

# --- 3. Docker ---------------------------------------------------------------
if command -v docker >/dev/null 2>&1; then
  log "Docker already installed - skipping"
else
  log "Installing Docker"
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME:-$VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update
  apt-get -y install docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin
fi
systemctl enable --now docker
if [[ "$REAL_USER" != "root" ]]; then
  usermod -aG docker "$REAL_USER"
fi

# --- 4. Free port 53 for Pi-hole ---------------------------------------------
log "Freeing port 53 for Pi-hole (turning off systemd-resolved's stub listener)"
mkdir -p /etc/systemd/resolved.conf.d
cat > /etc/systemd/resolved.conf.d/pihole.conf <<'EOF'
[Resolve]
DNSStubListener=no
EOF
ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
systemctl restart systemd-resolved

# --- 5. Stack folder + config ------------------------------------------------
log "Setting up $STACK_DIR"
mkdir -p "$STACK_DIR"/{homeassistant,jellyfin/config,jellyfin/cache,pihole/etc,whisper,piper,openwakeword,gluetun,qbittorrent}
mkdir -p "$STACK_DIR"/{prowlarr,sonarr,radarr,bazarr}
mkdir -p "$STACK_DIR"/magicmirror/{config,modules,css}

cp "$SCRIPT_DIR/docker-compose.yml" "$STACK_DIR/docker-compose.yml"

if [[ -f "$STACK_DIR/.env" ]]; then
  log ".env already exists - keeping your settings"
else
  cp "$SCRIPT_DIR/env.example" "$STACK_DIR/.env"

  # Group that owns /dev/dri/renderD128, so Jellyfin can use the GPU
  RENDER_GID="$(getent group render | cut -d: -f3)" || true
  [[ -n "${RENDER_GID:-}" ]] || RENDER_GID="$(getent group video | cut -d: -f3)"
  sed -i "s|^RENDER_GID=.*|RENDER_GID=${RENDER_GID}|" "$STACK_DIR/.env"

  if grep -q '^PIHOLE_PASSWORD=auto$' "$STACK_DIR/.env"; then
    PIHOLE_PASSWORD="$(openssl rand -hex 8)"
    sed -i "s|^PIHOLE_PASSWORD=auto$|PIHOLE_PASSWORD=${PIHOLE_PASSWORD}|" "$STACK_DIR/.env"
  fi

  # qBittorrent writes files as your user, so you can move/delete them normally
  if [[ "$REAL_USER" != "root" ]]; then
    PUID="$(id -u "$REAL_USER")"; PGID="$(id -g "$REAL_USER")"
  else
    PUID=1000; PGID=1000
  fi
  sed -i "s|^PUID=auto$|PUID=${PUID}|; s|^PGID=auto$|PGID=${PGID}|" "$STACK_DIR/.env"
fi
chmod 600 "$STACK_DIR/.env"

if [[ ! -f "$STACK_DIR/magicmirror/config/config.js" ]]; then
  cp "$SCRIPT_DIR/magicmirror-config.js" "$STACK_DIR/magicmirror/config/config.js"
fi

DATA_PATH="$(grep -E '^DATA_PATH=' "$STACK_DIR/.env" | cut -d= -f2- | tr -d "'\"")"
[[ -n "$DATA_PATH" ]] || die "DATA_PATH is empty in $STACK_DIR/.env"
mkdir -p "$DATA_PATH"/{torrents,media}/{movies,tv,music}

chown -R "$REAL_USER":"$REAL_USER" \
  "$STACK_DIR"/{docker-compose.yml,.env,magicmirror,qbittorrent,prowlarr,sonarr,radarr,bazarr} \
  "$DATA_PATH" 2>/dev/null || true

# --- 6. Tailscale (remote access to everything, from anywhere) ---------------
if command -v tailscale >/dev/null 2>&1; then
  log "Tailscale already installed - skipping"
else
  log "Installing Tailscale"
  curl -fsSL https://tailscale.com/install.sh | sh
fi
systemctl enable --now tailscaled

# --- 7. Start everything -----------------------------------------------------
cd "$STACK_DIR"
log "Pulling images (first time takes a few minutes)"
docker compose pull

NORD_KEY="$(grep -E '^NORD_WIREGUARD_KEY=' .env | cut -d= -f2- | tr -d "'\"")"
if [[ -n "$NORD_KEY" ]]; then
  log "Starting all containers"
  docker compose up -d
  VPN_READY=1
else
  log "Starting containers (skipping VPN + qBittorrent - no NordVPN key yet)"
  mapfile -t SERVICES < <(docker compose config --services | grep -vE '^(gluetun|qbittorrent)$')
  docker compose up -d "${SERVICES[@]}"
  VPN_READY=0
fi

IP="$(hostname -I | awk '{print $1}')"
PW="$(grep -E '^PIHOLE_PASSWORD=' .env | cut -d= -f2-)"

cat <<EOF

$(printf '\033[1;32m')All set!$(printf '\033[0m')  Give it a minute to start, then open:

  Home Assistant   http://${IP}:8123
  Jellyfin         http://${IP}:8096
  Pi-hole          http://${IP}:8053/admin     password: ${PW}
  MagicMirror      http://${IP}:8080

  Voice services (add these in Home Assistant -> Wyoming Protocol):
    Whisper (speech-to-text)   host 127.0.0.1  port 10300
    Piper   (text-to-speech)   host 127.0.0.1  port 10200
    openWakeWord               host 127.0.0.1  port 10400

  Prowlarr (indexers)  http://${IP}:9696
  Sonarr   (TV)        http://${IP}:8989
  Radarr   (movies)    http://${IP}:7878
  Bazarr   (subtitles) http://${IP}:6767

  Library:   ${DATA_PATH}/media/{movies,tv,music}
  Downloads: ${DATA_PATH}/torrents/{movies,tv,music}
EOF

if [[ "$VPN_READY" -eq 1 ]]; then
  cat <<EOF

  qBittorrent      http://${IP}:8085   (via NordVPN)
    First login: user 'admin', temporary password is in the log:
      docker logs qbittorrent 2>&1 | grep -i password
    Check the VPN is working:
      docker exec gluetun wget -qO- https://ipinfo.io/ip   (should NOT be your home IP)
EOF
else
  warn "qBittorrent/VPN not started. Get your key with ./get-nord-key.sh TOKEN,"
  warn "put it in ${STACK_DIR}/.env as NORD_WIREGUARD_KEY=..., then:"
  warn "  cd ${STACK_DIR} && docker compose up -d"
fi

echo
echo "  Log out and back in so you can run 'docker' without sudo."
echo "  Next steps are in README.md."

# Tailscale login last, because it waits for you to approve it in a browser.
if ! tailscale status >/dev/null 2>&1; then
  log "Log in to Tailscale - open the link below on any device"
  # --accept-dns=false: the server keeps its own DNS setup (it IS the DNS server)
  tailscale up --accept-dns=false
  echo "  Tailscale IP: $(tailscale ip -4 2>/dev/null | head -n1)"
fi
