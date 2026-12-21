#!/usr/bin/env bash
# Installateur de Wiertz Concept sur le VPS de Done. (celui de la Station). À lancer une seule fois :
#   curl -fsSL https://raw.githubusercontent.com/Madebydone/done-medias/main/wiertz/setup.sh -o wiertz-setup.sh && sudo bash wiertz-setup.sh
# Il ne touche ni à la Station ni à Caddy : il ajoute un service séparé sur le port 8090.
set -euo pipefail
REPO_SSH="git@github.com:Madebydone/wiertz-concept.git"
DIR=/opt/wiertz
say() { printf "\n\033[1;34m▶ %s\033[0m\n" "$*"; }
ok()  { printf "\033[1;32m✔ %s\033[0m\n" "$*"; }
[ "$(id -u)" = 0 ] || { echo "Lance ce script avec sudo : sudo bash wiertz-setup.sh"; exit 1; }
command -v node >/dev/null || { echo "Node n'est pas installé : ce script se lance sur le serveur de la Station."; exit 1; }

say "1/4 Accès au code sur GitHub (dépôt privé)"
id wiertz >/dev/null 2>&1 || useradd -m -s /bin/bash wiertz
mkdir -p "$DIR" && chown wiertz:wiertz "$DIR"
sudo -u wiertz mkdir -p /home/wiertz/.ssh
[ -f /home/wiertz/.ssh/id_ed25519 ] || sudo -u wiertz ssh-keygen -t ed25519 -N "" -C "wiertz-vps" -f /home/wiertz/.ssh/id_ed25519 -q
sudo -u wiertz bash -c 'ssh-keyscan -t ed25519 github.com >> ~/.ssh/known_hosts 2>/dev/null'
if ! sudo -u wiertz git ls-remote "$REPO_SSH" >/dev/null 2>&1; then
  echo
  echo "Copie TOUTE la ligne ci-dessous (elle commence par ssh-ed25519) :"
  echo
  cat /home/wiertz/.ssh/id_ed25519.pub
  echo
  echo "Puis sur GitHub : dépôt Madebydone/wiertz-concept > Settings > Deploy keys > Add deploy key"
  echo "  Title : VPS Wiertz   ·   Key : colle la ligne   ·   NE coche PAS 'Allow write access'   ·   Add key"
  read -rp "Quand c'est fait, appuie sur Entrée… " _
  until sudo -u wiertz git ls-remote "$REPO_SSH" >/dev/null 2>&1; do read -rp "GitHub refuse encore l'accès. Vérifie la clé puis appuie sur Entrée… " _; done
fi
[ -d "$DIR/.git" ] || sudo -u wiertz git clone -q "$REPO_SSH" "$DIR"
ok "Code récupéré"

say "2/4 Mot de passe (rien ne s'affiche quand tu tapes : c'est normal)"
if [ ! -f "$DIR/.env" ]; then
  read -rsp "Choisis le mot de passe de wiertz.madebydone.be : " PW; echo
  printf 'PORT=8090\nWIERTZ_PASSWORD=%s\nWIERTZ_SECRET=%s\n' "$PW" "$(openssl rand -hex 32)" > "$DIR/.env"
  chown wiertz:wiertz "$DIR/.env" && chmod 600 "$DIR/.env"
fi
ok "Réglages enregistrés"

say "3/4 Démarrage"
cp "$DIR/deploy/wiertz.service" /etc/systemd/system/wiertz.service
systemctl daemon-reload && systemctl enable --now wiertz >/dev/null 2>&1 && systemctl restart wiertz
install -m 755 "$DIR/deploy/update.sh" /usr/local/bin/wiertz-update

say "4/4 Sauvegardes et mises à jour automatiques"
cat > /etc/cron.d/wiertz <<'CRON'
# sauvegarde chaque nuit (base + photos, 7 jours glissants) et mise à jour du code toutes les 5 minutes
25 3 * * * wiertz sqlite3 /opt/wiertz/data/wiertz.db ".backup /opt/wiertz/data/backup-$(date +\%u).db" && tar -czf /opt/wiertz/data/photos-$(date +\%u).tgz -C /opt/wiertz/data photos
*/5 * * * * root /usr/local/bin/wiertz-update >> /var/log/wiertz-update.log 2>&1
CRON
sleep 2
if systemctl is-active --quiet wiertz && curl -fsS http://127.0.0.1:8090/healthz >/dev/null; then ok "Wiertz Concept tourne"; else echo "⚠ Le service ne démarre pas : envoie à Claude le résultat de  journalctl -u wiertz -n 40"; fi
echo
echo "════════════════════════════════════════════════════════════"
echo " Installation terminée. Dis à Claude : « c'est installé »."
echo " Il activera ensuite l'adresse https://wiertz.madebydone.be"
echo "════════════════════════════════════════════════════════════"
