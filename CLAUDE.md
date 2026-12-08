# BBS boombass.net (C64 Ultimate)

BBS avec client maison en assembleur (C64U, à venir) et serveur Python (`server/`, stdlib seulement).
Spécification : `SPEC.md` ; protocole : `docs/protocole.md` (à garder à jour avec le code).
Règles communes et pièges de l'Ultimate : `~/Projet_C64/BaseC64/` (lire `ultimate.md` avant le code réseau).

- Serveur local : `cd server && python3 -m bbs --port 6464` (le 6464 est ouvert dans ufw pour les tests ; le port
  public prévu est 6480 sur boombass).
- Tests : `cd server && .venv/bin/pytest -q` (venv : `python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt`).
- Déploiement : `deploy/deployer.sh` (alias SSH `bbs-vps`, clé dédiée) déploie HEAD dans `~/bbs/app`, teste sur le
  VPS, puis redémarre le service utilisateur `bbs` (port 6480). Données : `~/bbs/data` (`db/bbs.db`, `banned_*.txt`,
  `files/index.txt`), jamais écrasées. Journal : `ssh bbs-vps journalctl --user -u bbs -f`.
- Fichiers à télécharger : `deploy/fichier.sh FICHIER "description" [nom]` (vérifie nom et taille, envoi relu, index sans
  doublon, puis liste vue par le code du serveur) ; `--liste`, `--retirer nom`.
- Forums : `deploy/forum.py` (forums, sujets, lire, poster, repondre, modifier, titre, deplacer, supprimer-message,
  supprimer-sujet, `envoyer` un courrier, `courriers` reçus sans les marquer lus ; auteur Stephan par défaut, `--auteur` ; éditeur Kate `-b`, `BBS_EDITEUR` pour un autre). Envoie son propre code par SSH et utilise `bbs.texte` du
  VPS. Essai local : `--base x.db --app server`. Les numéros de messages effacés peuvent resservir (pas d'AUTOINCREMENT).
- Com avec les membres (posts, réponses, courriers) : dossier privé `~/Projet_C64/BBS_Com/` (règles, journal,
  brouillons). Ne plus la noter dans `HISTORY.md`, qui est public.
- Git : commits avec l'adresse noreply GitHub (config locale du dépôt), jamais l'adresse Gmail.
