#!/usr/bin/env bash
# Branche un site (un dépôt GitHub privé de Madebydone) sur le serveur de Done. : il est cloné dans /opt/sites/<nom>/
# puis mis à jour tout seul à chaque « push » sur main. La Station le sert sur https://<nom>.madebydone.be.
# À lancer une fois par site, sur le serveur :
#   curl -fsSL https://raw.githubusercontent.com/Madebydone/done-medias/main/sites/setup.sh -o site-setup.sh && sudo bash site-setup.sh Helene-Wouters
set -euo pipefail
REPO="${1:-}"
[ -n "$REPO" ] || { echo "Indique le nom du dépôt : sudo bash site-setup.sh Helene-Wouters"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "Lance ce script avec sudo : sudo bash site-setup.sh $REPO"; exit 1; }
SLUG="$(echo "$REPO" | tr '[:upper:]' '[:lower:]')"
[[ "$SLUG" =~ ^[a-z0-9-]+$ ]] || { echo "Nom de dépôt inattendu : $REPO"; exit 1; }
DIR="/opt/sites/$SLUG"; KEY="/home/sites/.ssh/$SLUG"; ALIAS="github-$SLUG"; URL="git@$ALIAS:Madebydone/$REPO.git"
say() { printf "\n\033[1;34m▶ %s\033[0m\n" "$*"; }
ok()  { printf "\033[1;32m✔ %s\033[0m\n" "$*"; }

say "1/3 Accès au dépôt Madebydone/$REPO (privé)"
id sites >/dev/null 2>&1 || useradd -m -s /bin/bash sites
mkdir -p /opt/sites && chown sites:sites /opt/sites && chmod 755 /opt/sites
sudo -u sites mkdir -p /home/sites/.ssh && chmod 700 /home/sites/.ssh
[ -f "$KEY" ] || sudo -u sites ssh-keygen -t ed25519 -N "" -C "vps-$SLUG" -f "$KEY" -q
sudo -u sites bash -c 'grep -q github.com ~/.ssh/known_hosts 2>/dev/null || ssh-keyscan -t ed25519 github.com >> ~/.ssh/known_hosts 2>/dev/null'
grep -q "Host $ALIAS\$" /home/sites/.ssh/config 2>/dev/null || sudo -u sites bash -c "printf 'Host %s\n  HostName github.com\n  User git\n  IdentityFile %s\n  IdentitiesOnly yes\n' '$ALIAS' '$KEY' >> ~/.ssh/config && chmod 600 ~/.ssh/config"
if ! sudo -u sites git ls-remote "$URL" >/dev/null 2>&1; then
  echo
  echo "Copie TOUTE la ligne ci-dessous (elle commence par ssh-ed25519) :"
  echo
  cat "$KEY.pub"
  echo
  echo "Puis sur GitHub : https://github.com/Madebydone/$REPO/settings/keys/new"
  echo "  Title : Serveur done.   ·   Key : colle la ligne   ·   NE coche PAS 'Allow write access'   ·   Add key"
  read -rp "Quand c'est fait, appuie sur Entrée… " _
  until sudo -u sites git ls-remote "$URL" >/dev/null 2>&1; do read -rp "GitHub refuse encore l'accès. Vérifie la clé puis appuie sur Entrée… " _; done
fi
[ -d "$DIR/.git" ] || sudo -u sites git clone -q "$URL" "$DIR"
ok "Site récupéré dans $DIR"

say "2/3 Mise à jour automatique"
cat > /usr/local/bin/sites-update <<'UPD'
#!/usr/bin/env bash
# Récupère la dernière version de chaque site de /opt/sites (branche main de son dépôt).
for d in /opt/sites/*/; do
  [ -d "$d.git" ] || continue
  cd "$d" || continue
  sudo -u sites git fetch -q origin main 2>/dev/null || { echo "$(date '+%F %T') $d : GitHub injoignable"; continue; }
  if [ "$(sudo -u sites git rev-parse HEAD)" != "$(sudo -u sites git rev-parse origin/main)" ]; then
    sudo -u sites git reset -q --hard origin/main && echo "$(date '+%F %T') $d mis à jour vers $(sudo -u sites git rev-parse --short HEAD)"
  fi
done
UPD
chmod 755 /usr/local/bin/sites-update
printf '# met à jour les sites de /opt/sites toutes les 2 minutes\n*/2 * * * * root /usr/local/bin/sites-update >> /var/log/sites-update.log 2>&1\n' > /etc/cron.d/sites
ok "Chaque push sur main sera en ligne en 2 à 3 minutes"

say "3/3 Vérification"
if [ -f "$DIR/index.html" ] && sudo -u station test -r "$DIR/index.html" 2>/dev/null; then ok "La Station peut lire le site"; else echo "⚠ index.html introuvable ou illisible dans $DIR : dis-le à Claude"; fi
echo
echo "════════════════════════════════════════════════════════════"
echo " Terminé. Dis à Claude : « c'est installé »."
echo " Adresse : https://$SLUG.madebydone.be"
echo "════════════════════════════════════════════════════════════"
