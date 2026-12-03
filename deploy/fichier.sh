#!/bin/bash
# Fichiers proposés au téléchargement sur le BBS en ligne (VPS, ~/bbs/data/files).
#
#   deploy/fichier.sh FICHIER "description" [nom-sur-le-bbs]   ajoute ou remplace un fichier
#   deploy/fichier.sh --retirer nom                             le retire de la liste (et efface le fichier)
#   deploy/fichier.sh --liste                                   la liste telle que le BBS la montre
#
# Nom sur le BBS : celui du fichier en minuscules si on ne le donne pas ; minuscules, chiffres, « . » et « - »,
# 16 caractères au plus (c'est aussi le nom écrit sur la SD du C64). 64 Ko au plus. Description : 30 caractères
# au plus, sans « | ». Le serveur relit la liste à chaque demande : pas de redémarrage.
set -euo pipefail
HOTE=${BBS_HOTE:-bbs-vps}

# La liste vue par le serveur lui-même (même code que la commande FILES : fichiers absents ou invalides masqués).
liste() {
  ssh "$HOTE" 'cd ~/bbs/app/server && python3 - <<EOF
import os, types
from bbs.server import Session
d = os.path.expanduser("~/bbs/data")
faux = types.SimpleNamespace(hub=types.SimpleNamespace(chemin=lambda n: os.path.join(d, n)))
l = Session.fichiers(faux)
for i, (nom, desc, taille) in enumerate(l, 1):
    print(f"{i:3}  {nom:16}  {taille:6} o  {desc}")
print(f"{len(l)} fichier(s) proposé(s)")
EOF'
}

# Remplace (ou ajoute) la ligne de NOM dans index.txt ; sans DESCRIPTION, la retire.
index() {
  ssh "$HOTE" "python3 - $(printf '%q ' "$1" "${2:-}")" <<'EOF'
import os, sys
nom, desc = sys.argv[1], sys.argv[2]
p = os.path.expanduser("~/bbs/data/files/index.txt")
lignes = open(p, encoding="utf-8").read().splitlines() if os.path.exists(p) else []
garde = [l for l in lignes if l.partition("|")[0].strip() != nom]
retirees = len(lignes) - len(garde)
if desc:
    garde.append(f"{nom}|{desc}")
with open(p + ".tmp", "w", encoding="utf-8") as f:
    f.write("\n".join(garde) + "\n")
os.replace(p + ".tmp", p)
print("index : " + ("remplacé" if retirees and desc else "ajouté" if desc else f"{retirees} ligne(s) retirée(s)"))
EOF
}

case "${1:-}" in
  --liste)
    liste ;;
  --retirer)
    nom=${2:?nom du fichier à retirer}
    index "$nom"
    ssh "$HOTE" "rm -f ~/bbs/data/files/'$nom'"
    liste ;;
  ""|-h|--help)
    sed -n 2,10p "$0" | cut -c3- ;;
  *)
    src=$1
    desc=${2:?description (30 caractères au plus)}
    nom=${3:-$(basename "$src" | tr 'A-Z' 'a-z')}
    [ -f "$src" ] || { echo "fichier introuvable : $src" >&2; exit 1; }
    [[ "$nom" =~ ^[a-z0-9.-]{1,16}$ ]] || { echo "nom refusé par le BBS : « $nom » (minuscules, chiffres, . et -, 16 caractères au plus) ; en donner un en 3e argument" >&2; exit 1; }
    [[ "$nom" != "index.txt" ]] || { echo "nom réservé : index.txt" >&2; exit 1; }
    taille=$(stat -c %s "$src")
    [ "$taille" -le 65535 ] || { echo "trop gros : $taille octets (65 535 au plus, le C64 compte sur 16 bits)" >&2; exit 1; }
    [[ "$desc" != *"|"* ]] || { echo "la description ne doit pas contenir « | »" >&2; exit 1; }
    [ ${#desc} -le 30 ] || echo "attention : description de ${#desc} caractères, le BBS n'en montrera que 30"
    # envoi sous un nom provisoire puis renommage : le BBS ne sert jamais un fichier à moitié copié
    scp -q "$src" "$HOTE:bbs/data/files/.$nom.envoi"
    ssh "$HOTE" "mv -f ~/bbs/data/files/.'$nom'.envoi ~/bbs/data/files/'$nom'"
    [ "$(ssh "$HOTE" "sha256sum < ~/bbs/data/files/'$nom'")" = "$(sha256sum < "$src")" ] \
      || { echo "le fichier relu sur le VPS diffère !" >&2; exit 1; }
    echo "envoyé : $nom ($taille octets, relu identique)"
    index "$nom" "$desc"
    liste ;;
esac
