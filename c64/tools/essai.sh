#!/bin/bash
# Banc des pannes (étape 5) : le proxy tools/panne.py écrit panne.log et lit la file « mode » dans SRVLOG_DIR.
# essai.sh NOM "FILE DE PANNES (\n)" "TOUCHES" "TEXTE ATTENDU" DÉLAI
S=${SRVLOG_DIR:?dossier de srv.log, panne.log, mode et tape.py (SRVLOG_DIR)}
U=~/Projet_C64/BaseC64/code-reutilisable/outils-pc/ultimate.py
nom=$1; printf "$2\n" > $S/mode; n0=$(wc -l < $S/panne.log); t0=$(date +%s)
[ -n "$3" ] && python3 $S/tape.py "$3" && sleep 2
if python3 $U attendre "$4" $5 > /dev/null; then r=OK; else r=ÉCHEC; fi
t=$(( $(date +%s) - t0 )); uci=$(python3 $U uci)
echo "=== $nom : $r en ${t} s (UCI $uci, file restante : $(tr '\n' ' ' < $S/mode))"
tail -n +$((n0 + 1)) $S/panne.log | grep -E "PANNE|connexion de|ferme|muet" | sed 's/^/    /'
