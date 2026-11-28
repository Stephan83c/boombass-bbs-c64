# BBS boombass.net (C64 Ultimate)

BBS avec client maison en assembleur (C64U, à venir) et serveur Python (`server/`, stdlib seulement).
Spécification : `SPEC.md` ; protocole : `docs/protocole.md` (à garder à jour avec le code).
Règles communes et pièges de l'Ultimate : `~/Projet_C64/BaseC64/` (lire `ultimate.md` avant le code réseau).

- Serveur local : `cd server && python3 -m bbs --port 6464` (le 6464 est ouvert dans ufw pour les tests ; le port
  public prévu est 6480 sur boombass).
- Tests : `cd server && .venv/bin/pytest -q` (venv : `python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt`).
- Git : commits avec l'adresse noreply GitHub (config locale du dépôt), jamais l'adresse Gmail.
