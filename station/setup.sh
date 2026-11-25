#!/usr/bin/env bash
# Installateur guidé de la Station V1 (Done.) — à lancer une seule fois sur un VPS Ubuntu 24.04 neuf :
#   curl -fsSL https://raw.githubusercontent.com/Madebydone/done-medias/main/station/setup.sh -o setup.sh && sudo bash setup.sh
set -euo pipefail
REPO_SSH="git@github.com:Madebydone/-station-v1.git"
DIR=/opt/station
say() { printf "\n\033[1;34m▶ %s\033[0m\n" "$*"; }
ok()  { printf "\033[1;32m✔ %s\033[0m\n" "$*"; }
[ "$(id -u)" = 0 ] || { echo "Lance ce script avec sudo : sudo bash setup.sh"; exit 1; }
export DEBIAN_FRONTEND=noninteractive

say "1/7 Mise à jour du serveur et outils de base (2-3 min)"
apt-get update -qq && apt-get upgrade -y -qq
apt-get install -y -qq curl git sqlite3 ufw ca-certificates gnupg debian-keyring debian-archive-keyring apt-transport-https >/dev/null
timedatectl set-timezone Europe/Brussels || true
ok "Serveur à jour"

say "2/7 Node.js 22 et Caddy (HTTPS automatique)"
if ! command -v node >/dev/null || [ "$(node -v | cut -c2-3)" -lt 22 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null && apt-get install -y -qq nodejs >/dev/null
fi
if ! command -v caddy >/dev/null; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -qq && apt-get install -y -qq caddy >/dev/null
fi
ok "Node $(node -v) et Caddy installés"

say "3/7 Pare-feu (SSH, HTTP, HTTPS uniquement)"
ufw allow OpenSSH >/dev/null; ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null; ufw --force enable >/dev/null
ok "Pare-feu actif"

say "4/7 Accès au code sur GitHub (dépôt privé)"
id station >/dev/null 2>&1 || useradd -m -s /bin/bash station
mkdir -p "$DIR" && chown station:station "$DIR"
sudo -u station mkdir -p /home/station/.ssh
[ -f /home/station/.ssh/id_ed25519 ] || sudo -u station ssh-keygen -t ed25519 -N "" -C "station-vps" -f /home/station/.ssh/id_ed25519 -q
sudo -u station bash -c 'ssh-keyscan -t ed25519 github.com >> ~/.ssh/known_hosts 2>/dev/null'
if ! sudo -u station git ls-remote "$REPO_SSH" >/dev/null 2>&1; then
  echo
  echo "Copie TOUTE la ligne ci-dessous (elle commence par ssh-ed25519) :"
  echo
  cat /home/station/.ssh/id_ed25519.pub
  echo
  echo "Puis sur GitHub : dépôt Madebydone/-station-v1 > Settings > Deploy keys > Add deploy key"
  echo "  Title : VPS Station   ·   Key : colle la ligne   ·   NE coche PAS 'Allow write access'   ·   Add key"
  read -rp "Quand c'est fait, appuie sur Entrée… " _
  until sudo -u station git ls-remote "$REPO_SSH" >/dev/null 2>&1; do read -rp "GitHub refuse encore l'accès. Vérifie la clé puis appuie sur Entrée… " _; done
fi
[ -d "$DIR/.git" ] || sudo -u station git clone -q "$REPO_SSH" "$DIR"
ok "Code récupéré"

say "5/7 Installation de l'application et du navigateur de captures (3-5 min)"
cd "$DIR"
sudo -u station npm ci --omit=dev --no-audit --no-fund --loglevel=error
npx --yes playwright install-deps chromium >/dev/null 2>&1 || true
sudo -u station npx playwright install chromium >/dev/null
ok "Application installée"

say "6/7 Réglages (rien ne s'affiche quand tu colles une clé : c'est normal)"
if [ ! -f "$DIR/.env" ]; then
  read -rsp "Choisis le mot de passe de ta Station (pour station.madebydone.be) : " PW; echo
  read -rsp "Colle la clé Google Maps (AIza…) : " GKEY; echo
  read -rsp "Colle la clé Anthropic (sk-ant-…), ou Entrée pour plus tard : " AKEY; echo
  TOPIC="station-done-$(openssl rand -hex 4)"
  cat > "$DIR/.env" <<EOF
V1_DOMAIN=madebydone.be
STATION_HOST=station.madebydone.be
STATION_PASSWORD=$PW
STATION_SECRET=$(openssl rand -hex 32)
NTFY_TOPIC=$TOPIC
GOOGLE_MAPS_KEY=$GKEY
ANTHROPIC_API_KEY=$AKEY
HUBSPOT_TOKEN=
INSTANTLY_API_KEY=
IG_DAILY=15
DAILY_V1=18
MIN_FIT=7
MIN_PREMIUM=7
MAX_WAVE=1
EOF
  chown station:station "$DIR/.env" && chmod 600 "$DIR/.env"
fi
ok "Réglages enregistrés (fichier $DIR/.env, lisible par la Station uniquement)"

say "7/7 Démarrage, sauvegardes et mises à jour automatiques"
cp "$DIR/deploy/Caddyfile" /etc/caddy/Caddyfile && systemctl reload caddy || systemctl restart caddy
cp "$DIR/deploy/station.service" /etc/systemd/system/station.service
systemctl daemon-reload && systemctl enable --now station >/dev/null 2>&1 && systemctl restart station
install -m 755 "$DIR/deploy/update.sh" /usr/local/bin/station-update
cat > /etc/cron.d/station <<'EOF'
# sauvegarde de la base chaque nuit (7 jours glissants) et mise à jour du code toutes les 5 minutes
15 3 * * * station sqlite3 /opt/station/data/station.db ".backup /opt/station/data/backup-$(date +\%u).db"
*/5 * * * * root /usr/local/bin/station-update >> /var/log/station-update.log 2>&1
EOF
sleep 2
systemctl is-active --quiet station && ok "La Station tourne" || { echo "⚠ La Station ne démarre pas : envoie à Claude le résultat de  journalctl -u station -n 40"; }

IP=$(curl -fsS4 https://api.ipify.org || hostname -I | awk '{print $1}')
TOPIC=$(grep ^NTFY_TOPIC= "$DIR/.env" | cut -d= -f2)
echo
echo "════════════════════════════════════════════════════════════"
echo " Installation terminée."
echo " Adresse IP du serveur : $IP"
echo " Canal d'alertes ntfy  : $TOPIC   (abonne-toi à ce nom dans l'app ntfy)"
echo " Étape suivante : la zone DNS de madebydone.be chez OVH (Claude te guide)."
echo "════════════════════════════════════════════════════════════"
