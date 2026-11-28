#!/bin/bash
# Usage : SRVLOG_DIR=<dossier contenant srv.log (journal du serveur local) et tape.py> c64/tools/sortir.sh
# Quitte le BBS proprement (menu puis 6) et vérifie : retour au BASIC, déconnexion vue par le serveur, UCI au repos.
S=${SRVLOG_DIR:?dossier de srv.log et de tape.py (SRVLOG_DIR)}
U=~/Projet_C64/BaseC64/code-reutilisable/outils-pc/ultimate.py
n0=$(grep -c deconnexion $S/srv.log)
for i in 1 2 3 4 5; do
  e=$(python3 $U ecran)
  if echo "$e" | grep -q "READY"; then echo "déjà au BASIC"; break; fi
  if echo "$e" | grep -q "Welcome"; then python3 $S/tape.py 6; python3 $U attendre READY 10 >/dev/null; break; fi
  if echo "$e" | grep -q "Register a new"; then python3 $S/tape.py 3; python3 $U attendre READY 10 >/dev/null; break; fi
  python3 $S/tape.py '{F7}'; sleep 1.5
done
python3 $U ecran | grep -q READY && echo "BASIC : oui" || { echo "BASIC : NON"; exit 1; }
[ $(grep -c deconnexion $S/srv.log) -gt $n0 ] && echo "serveur : déconnexion vue" || { echo "serveur : PAS de déconnexion"; exit 1; }
[ "$(python3 $U uci)" = "00 c9" ] && echo "UCI : repos" || { echo "UCI : PAS au repos"; exit 1; }
