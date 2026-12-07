# boombass.net, un BBS pour le C64 Ultimate

🇫🇷 Français · [🇬🇧 English](README.md)

Un BBS moderne pour le **Commodore 64 Ultimate**, avec son propre client écrit en assembleur 6502. Contrairement à un
BBS telnet, le serveur envoie des **données** (listes, messages, lignes de chat) et c'est le C64 qui dessine
l'interface : menus numérotés, éditeur de texte local, défilement, notifications. Il parle au serveur par l'interface
réseau de l'Ultimate (UCI/TCP) : ni émulation de modem, ni programme de terminal.

![Écran d'accueil, capturé sur un vrai C64 Ultimate](docs/accueil.png)

*L'écran d'accueil, relu dans la mémoire d'un vrai C64 Ultimate par son API REST (`c64/tools/ecran_png.py`).*

- **Forums** : 5 forums, sujets et réponses, pages de 9 sujets / 5 messages.
- **Courrier privé** : compteur de non-lus au menu, notification à l'arrivée d'un courrier.
- **Chat en direct** : 3 salles (`lobby`, `c64`, `sid`) avec les 10 dernières lignes, une couleur par pseudo.
- **Téléchargements** vers la carte SD (`/SD/BBS`, sinon `/USB0/BBS` ou `/USB1/BBS`), somme de contrôle vérifiée ; **R** lance
  aussitôt le programme téléchargé (lu sur la SD, le BBS se déconnecte proprement et s'efface).
- **Qui est en ligne**, reconnexion automatique (3, 10 puis 20 s), connexion automatique au compte en option.
- Thème arc-en-ciel dans le style du SID Jukebox : titre géant animé, filets arc-en-ciel.

```
 ┌─────────────────┐  lignes de texte, TCP :6480  ┌───────────────────────────┐
 │ serveur (Python)│ ◄──────────────────────────► │ C64 Ultimate              │
 │ server/bbs/     │  FORUMS, READ, SAY, …        │ c64/ (6502, Kick Asm.)    │
 │ SQLite bbs.db   │ ──► T|…, B|…, CHAT|…         │ UCI : TCP + carte SD (DOS)│
 └─────────────────┘                              └───────────────────────────┘
```

## Se connecter

1. Télécharger `bbs.prg` depuis la [dernière release](../../releases/latest).
2. Sur le C64 Ultimate, activer la **Command Interface** (menu de l'Ultimate, *C64 and cartridge settings*) et
   vérifier que le réseau fonctionne.
3. Lancer `bbs.prg` (depuis la carte SD, une clé USB ou l'API REST). Il se connecte à `boombass.net`, port 6480.
4. Choisir **2 Register a new account** (pseudo : 3 à 12 lettres, chiffres ou `-` ; mot de passe : 6 à 16 caractères).

> **Les mots de passe circulent en clair** entre le C64 et le serveur (pas de TLS sur le C64). Ne pas reprendre un mot
> de passe utilisé ailleurs. Sur le serveur, ils sont stockés hachés (scrypt).

Après une connexion manuelle, le BBS propose de se connecter seul la prochaine fois : le pseudo et le mot de passe sont
alors gardés dans `/SD/BBS/bbs.cfg`, en clair. **4 Forget saved login** sur l'écran d'accueil vide ce fichier.

## Touches

| Où | Touches |
|---|---|
| Accueil | **1** connexion · **2** nouveau compte · **3** quitter · **4** oublier la connexion enregistrée |
| Menu | **1** Forums · **2** Courrier · **3** Chat · **4** Téléchargements · **5** Qui est en ligne · **6** Quitter (les lettres F M C D W Q marchent aussi) |
| Listes | **1-9** ouvre un élément · curseur haut/bas + RETURN · curseur gauche/droite : page précédente/suivante · **N** nouveau sujet · dans le courrier : **S** écrire, **D** effacer |
| Lecture | curseur haut/bas défile · ESPACE écran suivant · curseur gauche/droite : page de messages précédente/suivante · **R** répondre |
| Éditeur | on tape à la fin, RETURN nouvelle ligne, DEL revient en arrière (coupure aux mots à 38 colonnes) · **F1** envoie · **F7** abandonne |
| Chat | taper puis RETURN · **F1** change de salle · **F7** retour |
| Téléchargements | **1-9** télécharge vers la SD · **R** lance le programme téléchargé |

**F7** revient d'un écran ; seul **Q** (Quit) déconnecte.

## Limites

Titres 30 caractères, lignes de message 38, messages 100 lignes, phrases de chat 72 caractères, fichiers 64 Ko. Le
texte utilise le jeu de caractères minuscule du C64 : le serveur ramène les accents à la lettre de base et remplace
`{ } | ~ \ ^ _ \``.

## Faire tourner son propre serveur

Python 3 (essayé en 3.13 et 3.14), bibliothèque standard seulement.

```sh
cd server
python3 -m bbs --port 6480 --db bbs.db --dir data
```

- `data/files/index.txt` : les fichiers proposés, une ligne `nom|description` par fichier (noms : minuscules,
  chiffres, `.` et `-`, 16 caractères au plus ; fichiers de 64 Ko au plus, à côté d'`index.txt`). Relu à chaque demande.
  `deploy/fichier.sh FICHIER "description" [nom]` en ajoute un sur un serveur joint par SSH (contrôles, envoi, index).
- Forums (sysop) : `deploy/forum.py` liste, lit, poste, répond, modifie (dans l'éditeur), renomme, déplace et efface
  sujets et messages sur un serveur joint par SSH, avec le nettoyage du serveur (alphabet du C64, 38 colonnes) ;
  `deploy/forum.py --help`.
- `data/banned_ips.txt`, `data/banned_words.txt` : une entrée par ligne (les mots bannis sont remplacés par des `*`).
- `data/version.txt` (facultatif) : dernière version du client en 1re ligne (`1.2`), message facultatif en 2e ; les
  clients plus anciens le voient dans la barre d'état après la connexion.
- Limites anti-abus (connexions par IP, commandes par minute, comptes par IP et par jour, échecs de connexion,
  messages par heure, clients qui ne lisent plus) : `Reglages` dans `server/bbs/server.py`, détaillées dans le
  protocole.
- `deploy/bbs.service` : unité `systemd --user` durcie (code en lecture seule, seul `data/db/` inscriptible ; exposition
  1,5 selon `systemd-analyze security`). Pour qu'elle survive à la déconnexion, un administrateur lance
  `sudo loginctl enable-linger <compte>`. `deploy/deployer.sh` est le script utilisé pour boombass.net (tests sur le
  serveur avant la bascule).
- Tests : `python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt && .venv/bin/pytest -q`
  (de bout en bout par TCP).

Le protocole (lignes de texte, champs séparés par `|`, une réponse par commande) est décrit dans
[docs/protocole.md](docs/protocole.md).

## Compiler le client

Java et [Kick Assembler](http://theweb.dk/KickAssembler/) 5.25.

```sh
cd c64
make KICKASS=/chemin/KickAss.jar SERVER=mon.serveur.net PORT=6480   # build/bbs.prg
make deploy ULTIMATE=192.168.1.27                                    # l'envoie et le lance par l'API REST
```

## Dossiers

| Dossier | Contenu |
|---|---|
| `server/` | serveur Python (asyncio, SQLite) et ses tests |
| `c64/` | client C64 : `src/` (assembleur), `tools/` (capture d'écran, proxy de pannes `panne.py`, frappe simulée) |
| `deploy/` | unité systemd et script de déploiement |
| `docs/` | protocole |

`SPEC.md` et `HISTORY.md` racontent la conception et la construction du projet.

## Licence

[GPL-3.0](LICENSE) © 2026 Stephan83c.
