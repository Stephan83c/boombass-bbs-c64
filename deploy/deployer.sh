#!/bin/bash
# Déploie le serveur (HEAD du dépôt, pas la copie de travail) sur le VPS et redémarre le service.
#   deploy/deployer.sh [--sans-tests]
# Hôte : alias SSH « bbs-vps » (~/.ssh/config). Données (~/bbs/data) jamais écrasées.
set -euo pipefail
cd "$(dirname "$0")/.."
HOTE=bbs-vps
REV=$(git rev-parse --short HEAD)
[ -z "$(git status --porcelain server deploy)" ] || echo "attention : modifications non commitées ignorées (on déploie $REV)"

git archive --format=tar HEAD server deploy | ssh "$HOTE" "
  set -e
  mkdir -p ~/bbs/data/db ~/bbs/data/files ~/.config/systemd/user
  [ -f ~/bbs/data/files/index.txt ] || printf '# nom|description (fichiers dans ce dossier, 64 Ko max)\n' > ~/bbs/data/files/index.txt
  touch ~/bbs/data/banned_ips.txt ~/bbs/data/banned_words.txt
  rm -rf ~/bbs/app.new && mkdir ~/bbs/app.new && tar -x -C ~/bbs/app.new
  echo $REV > ~/bbs/app.new/REVISION
"
if [ "${1:-}" != "--sans-tests" ]; then
  ssh "$HOTE" "
    set -e
    [ -x ~/bbs/venv/bin/pytest ] || { python3 -m venv ~/bbs/venv && ~/bbs/venv/bin/pip install -q -r ~/bbs/app.new/server/requirements-dev.txt; }
    cd ~/bbs/app.new/server && ~/bbs/venv/bin/pytest -q -p no:cacheprovider
  "
fi
ssh "$HOTE" "
  set -e
  rm -rf ~/bbs/app.old; [ -d ~/bbs/app ] && mv ~/bbs/app ~/bbs/app.old; mv ~/bbs/app.new ~/bbs/app
  find ~/bbs/app -name __pycache__ -prune -exec rm -rf {} +
  cp ~/bbs/app/deploy/bbs.service ~/.config/systemd/user/
  systemctl --user daemon-reload
  systemctl --user enable -q bbs
  systemctl --user restart bbs
  sleep 1
  systemctl --user --no-pager status bbs | head -5
"
echo "déployé : $REV"
