# Historique du BBS boombass.net

BBS moderne pour C64 Ultimate : client maison en assembleur (Kick Assembler) sur le C64U, serveur Python (asyncio,
bibliothèque standard) prévu sur le VPS boombass. Spécification : `SPEC.md` ; protocole : `docs/protocole.md`.

## 2026-11-28 : naissance du projet, étapes 1 à 5 (une seule journée)

### Le choix
Recherche d'un nouveau projet C64 « en ligne ». Pistes passées en revue : navigateur Gemini/Gopher (Gemini impose TLS,
donc une passerelle sur le VPS ; Gopher passe en clair), BBS telnet (les terminaux CCGMS/StrikeTerm existent déjà avec
l'émulation modem de l'Ultimate). Choix de l'utilisateur : **« une espèce de BBS avec mon propre client »**. L'idée
Gopher/Gemini reste dans un coin.

Décisions : forums + messages privés + chat en direct + fichiers vers la SD (B1) ; pseudo + mot de passe (B2), en clair
sur le réseau avec avertissement, haché scrypt côté serveur (B7) ; telnet plus tard (B3) ; interface en anglais (B4) ;
minuscules (B5) ; serveur sur boombass, port prévu 6480 (B6) ; nom **boombass.net**.

### Étape 1 : protocole et serveur (`e678e98`)
Texte par lignes, champs séparés par `|`, une réponse par commande (ligne simple ou liste terminée par `END`), messages
non sollicités `CHAT`/`NOTE`/`BYE` jamais au milieu d'une réponse (une réponse = un seul write). Alphabet du jeu
minuscule du C64 (accents et symboles absents convertis par le serveur). Serveur : comptes, 5 forums, sujets et réponses,
courrier, 3 salles de chat avec historique, qui est en ligne, fichiers choisis par le sysop (`files/index.txt`), limites
anti-abus (connexions par IP, commandes/min, comptes par IP et par jour, échecs de connexion, mots et IP bannis), RST à la
reconnexion du même compte. 14 tests pytest de bout en bout par TCP.

### Étape 2 : client C64, chat (`27db3eb`)
Réutilise `net.asm` du jukebox v2.0 (UCI, ouverture par nom d'hôte). Connexion permanente : les lectures UCI ne bloquent
pas (« NO DATA: 11 »), le client interroge le socket dans sa boucle ; PING toutes les 60 s. Vérifié sur le C64U contre un
serveur local : compte, chat avec un client PC, coupure aux mots, changement de salle, déconnexion propre, reconnexion et
reconnexion du compte automatiques, « logged in elsewhere ».

### Étape 3 : forums et courrier (`344cae9`)
Listes à curseur, visionneuse avec défilement (texte en `$5000-$9FFF`, tables en `$B000`), éditeur « machine à écrire »
(coupure aux mots à 38 caractères, F1 envoie, F7 abandonne). Serveur : `READ|id|0` = dernière page (pour afficher sa
réponse). F7 ne déconnecte plus au menu (seul Q) après une fausse manœuvre en test.

### Étape 4 : téléchargements (`4ac39df`)
Écriture au fil de l'eau sur la SD par l'UCI DOS (cible `$01`) dans `/SD/BBS` (créé par CREATE_DIR `$16`, vérifié), somme
de contrôle ; 13 Ko en ~7,7 s, fichiers identiques relus par FTP. Fichiers limités à 64 Ko.

### Thème (`4b9de87` à `18ceb19`)
Style « arc-en-ciel » du SID Jukebox choisi par l'utilisateur : titre géant animé (police minuscule de la ROM agrandie
2 × 3, `tools/mkbig.py`), finalement **« BBS » géant + « boombass.net » normal, calé en haut à gauche** ; filets aux
couleurs des vu-mètres du jukebox ; une couleur par pseudo dans le chat (le sien en jaune) ; chiffres 1-9 dans les menus
et les listes (9 éléments par page). Écran déplacé en `$C000`, jeu de caractères en RAM `$C800`.
**Bug** : `$D018 = $04` faisait lire le jeu en `$D000` : écran illisible sur le vrai C64, alors que mes captures étaient
parfaites (l'outil relisait l'adresse supposée). Corrigé (`$02`) ; `tools/ecran_png.py` lit maintenant la configuration
réelle du VIC. Leçon notée dans `BaseC64/bugs.md`.

### Connexion automatique (`6cb2e27`)
Après une connexion manuelle : « Log in automatically on this C64? » ; oui = `/SD/BBS/bbs.cfg` (`pseudo|motdepasse`).
Au démarrage : « Logging in as … » 2 s (une touche = accueil), option « 4 Forget saved login ».
Incident : un redéploiement avec le BBS encore connecté (F7 répétés arrêtés dans une liste) ; l'Ultimate a fermé le
socket au lancement. D'où `tools/sortir.sh` (BASIC + déconnexion vue par le serveur + UCI au repos avant tout déploiement).

### Étape 5 : pannes et endurance (`6d66b1c`)
Proxy `tools/panne.py` (file de pannes : FIN/RST/silence/compte-gouttes/ligne parasite, à l'acceptation, à une commande ou
après N octets) et banc `tools/essai.sh`. Tout passe sur le C64U : le client revient seul au menu, l'UCI ne se bloque
jamais, un silence est détecté en 10 s. Ajouts : listes tolérantes aux lignes inattendues, reconnexion espacée (3, 10,
puis 20 s). Constat : après ~15 reconnexions en 3 min, le FTP de l'Ultimate a échoué une minute (sockets en cours de
libération). Endurance : 6 min 20 s au repos, un PING par minute, aucune déconnexion.

### Lancer un programme (`800fa85`)
Question de l'utilisateur : passer d'une appli à l'autre **sans toucher à la mémoire du jukebox**. Dans Downloads, R lance
le fichier : lecture sur la SD en `$5000`, déconnexion propre, chargeur dans le tampon cassette (`src/launch.asm`), état
propre (IOINIT, RESTOR, CINT, BASIC) puis RUN. Vérifié : le jukebox v2.0 téléchargé depuis le BBS démarre et joue.
Bugs : pointeur du nom écrasé par le changement de dossier ; copie du chargeur en `dex/bpl` limitée à 128 octets (trouvé
dans VICE avec `tests/runtest.asm`).

## 2026-12-03 : relecture sécurité et mise en ligne

### Relecture sécurité (`e5cb9e4`)
Bon point de départ (SQL paramétré, textes nettoyés, chemins filtrés, scrypt), mais 6 trous prouvés par des essais :
client qui ne lit plus jamais oublié (`close()` d'asyncio attend le client : une IP a tenu 21 sessions pour 6
permises ; corrigé par `transport.abort()`, délai sur `drain()`, coupure à 256 Ko en attente), lignes `B` sans fin en
mémoire, aucune limite de messages, entier énorme qui coupait la connexion (`OverflowError` de SQLite), scrypt mis en
file sans limite, refus de POST/REPLY/SEND envoyé avant `END` (décalait le dialogue). 6 tests ajoutés (20 en tout), qui
échouent sur l'ancien code. Piège asyncio noté dans `BaseC64/bugs.md`. Laissés en l'état : mots de passe en clair
(B7), plafond global de 200 connexions (le minimum de 4 caractères est passé à 6 le soir même, voir plus bas).

### Mise en ligne (`612004b`)
Compte dédié sur le VPS (Fedora 44, Python 3.14), clé SSH dédiée, service systemd utilisateur durci (exposition 1,5) :
code en lecture seule, seule la base est inscriptible. `deploy/deployer.sh` teste sur le VPS avant de basculer.
L'utilisateur a activé le linger, ouvert 6480 dans firewalld et changé le mot de passe SSH provisoire. Vérifié depuis
le PC par Internet.

### Dépôt GitHub et release v1.0 (`015cd87`, tag `v1.0`)
Avant publication : nom du compte du VPS retiré de `deploy/bbs.service` (historique local réécrit, rien n'était encore
poussé), alias SSH renommé `bbs-vps`, historique entier vérifié (adresse noreply seulement). README en anglais et en
français. Client passé en v1.0 (seules les deux chaînes de version changent par rapport à la v0.1 testée sur le C64U).
Dépôt public `Stephan83c/boombass-bbs-c64`, tag `v1.0`, release avec `bbs.prg` (relu identique après téléchargement).
Le SID Jukebox v2.0 (identique à sa release) est proposé dans les téléchargements du BBS.

### Après la release
- Licence **GPL-3.0** (`593af4a`), comme My SID Jukebox ; ajoutée après le tag, qui n'a pas été déplacé (l'archive
  des sources de la v1.0 n'a donc pas `LICENSE`).
- Capture de l'écran d'accueil dans les README (`3c632e9`), relue dans la mémoire du vrai C64U par `ecran_png.py`, client
  v1.0 connecté au serveur en ligne. Choix de l'utilisateur : l'accueil seulement, aucun compte de démo sur le serveur.
- Mot de passe : **6 caractères minimum** à la création (`2ecb94a`, déployé) ; la connexion des comptes existants ne
  vérifie pas la longueur. Vérifié depuis Internet (5 caractères refusés, aucun compte créé).
- Client v1.0 déposé par FTP dans `/SD/ftp/PROG/bbs.prg` du C64U (relu identique).
- **Premier usage réel** : l'utilisateur s'est connecté au serveur en ligne depuis son C64U, a choisi la connexion
  automatique (`/SD/BBS/bbs.cfg`) et a téléchargé le jukebox (`/SD/BBS/jukebox-sid.prg`, 8 776 octets). Anciens
  fichiers de test du 28/11 (`bbs.prg` de 13 Ko, `hello.txt`) effacés de `/SD/BBS` à sa demande.
- **`deploy/fichier.sh`** (`b4ef604`), demandé par l'utilisateur pour proposer ses propres fichiers : ajout ou
  remplacement (`FICHIER "description" [nom]`), `--retirer`, `--liste`. Refuse avant l'envoi un nom hors de l'alphabet du
  BBS, plus de 64 Ko ou un `|` dans la description ; envoi sous un nom provisoire puis renommage, relu par sha256 ;
  `index.txt` réécrit sans doublon ; liste affichée par le code même du serveur (`Session.fichiers`). Essayé sur le
  serveur en ligne avec un fichier jetable (refus, apostrophe dans la description, remplacement, retrait), liste revenue
  au seul jukebox. Rappel donné : R ne lance que les programmes d'un seul fichier de 28 Ko au plus.
- Lien `~/bbs-fichier.sh` → `deploy/fichier.sh` dans le home de l'utilisateur (lien plutôt que copie : suit les mises
  à jour du dépôt ; à refaire si le dossier du projet est déplacé). Essayé depuis le home (`--liste`).
- Annonce Discord rédigée (version longue, puis message court choisi par l'utilisateur : client rapide, chat, forums,
  courrier, téléchargement et lancement, lien vers la dernière release).
- Question « F1 room ? » : dans le chat, F1 passe au salon suivant (lobby → c64 → sid). Libellé jugé peu parlant :
  « F1 next room » proposé pour la prochaine version du client.
- Question « ça marche en telnet ? » : non, le serveur ne parle que le protocole du client maison. Accès telnet
  (B3 : port à part, menus dessinés par le serveur en PETSCII/ASCII, mêmes comptes) présenté ; **l'utilisateur ne le
  veut pas pour l'instant** (« c'est très bien comme ça »).
- **1541 Ultimate-II+** (signalé par l'utilisateur) : pas de `/SD` ni de `/USB1`, la clé est `/USB0`. Le client
  essaie maintenant `/SD`, `/USB0` puis `/USB1` (`dos_folder`) pour les téléchargements, **R** et `bbs.cfg`. Compilé,
  pas encore essayé sur un Ultimate-II+. Version laissée à 1.0 à la demande de l'utilisateur.
  `bbs.prg` de la release v1.0 remplacé par ce client (16 031 octets, relu identique ; le tag ne bouge pas, ses
  sources n'ont donc pas `/USB0`).

- 2026-12-05 : `belotelan.prg` des téléchargements remplacé par BELOTE LAN C64 v2.1 (46 528 octets, relu identique ;
  description « Belote-GameCard online v2.1 »), par `deploy/fichier.sh`.
- 2026-12-05 : premier sujet du BBS, annonce de BELOTE LAN C64 v2.1 dans le forum Commodore 64, au nom de
  Stephan, écrit dans la base par `Base.nouveau_sujet` (même nettoyage et coupure à 38 colonnes que le serveur).
- 2026-12-05 : outil d'édition des forums pour le sysop, `deploy/forum.py` (lister, lire, poster, répondre, modifier
  dans l'éditeur, renommer, déplacer, effacer), par SSH comme `fichier.sh` ; texte passé par `bbs.texte` du VPS. Essayé
  sur une base locale, puis en lecture sur le VPS.
- 2026-12-05 : annonce du BBS pour le forum de Lemon64 rédigée (anglais, BBCode) : client 6502 qui dessine lui-même
  l'interface, forums, courrier, chat, téléchargements avec R, connexion en 3 étapes, Ultimate-II+ pas encore essayé,
  mot de passe en clair, lien vers la release et le dépôt. Capture de l'accueil en `[img]` (raw GitHub). Seulement le
  BBS, sans la belote, à la demande de l'utilisateur ; c'est lui qui poste.
- 2026-12-05 : **R** sur la belote (46 528 octets) disait « Not on the SD card (download it first) or too big » : R
  ne lance que 28 Ko (`RUN_BUF` $5000-$C000), et ce message unique était lu comme « introuvable ». `load_file` rend
  maintenant `rl_err` : « Not found: download it first. », « Too big to run here (28 KB max). » ou « Can't run this
  file (not a program). ». La ligne de note fait 38 caractères : l'ancien message était coupé, deux autres aussi
  (raccourcis). Lancement direct des gros programmes (chargeur qui lit la carte par blocs) proposé, non retenu pour
  l'instant. Essayé sur le C64U par l'utilisateur ; `bbs.prg` de la release v1.0 remplacé (16 134 octets, relu
  identique ; version laissée à 1.0, le tag ne bouge pas).
- 2026-12-07 : premier retour de Lemon64 (diskonnect) : chargement rapide, mais il ne trouvait pas comment passer du
  titre au corps du message (clavier du C64U en mode joystick), puis a été déconnecté en écrivant. **Aide** : la saisie
  sur une ligne (`ask_field` : titre d'un sujet, « To: » et « Subject: » d'un courrier) gardait la ligne d'aide de
  l'écran précédent ; elle affiche maintenant « RETURN next   STOP cancel » (plus courte que celle de l'éditeur, qui
  la recouvre). Vu sur le C64U. **Déconnexion** : pas l'inactivité du serveur. Éditeur de réponse ouvert 7 min 17 s
  sans rien toucher sur le BBS en ligne : connexion gardée par le PING (une seule déconnexion au journal, le Log off).
  Au journal, sa séance de 02:23 coupée à 02:30, reconnexion automatique 2 s plus tard, sujet posté à 02:35. Cause
  inconnue (son réseau ?) ; le journal du serveur ne dit pas pourquoi une connexion se ferme.
- 2026-12-07 : **release v1.1** (tag `v1.1`) : client passé en 1.1 (`VERSION` du Makefile), essayé sur le C64U (connexion,
  en-tête « v1.1 »). Contient `/USB0`, les messages de R et l'aide « RETURN next » (les deux premiers étaient déjà
  dans le `bbs.prg` remplacé de la v1.0), et `LICENSE` dans les sources. Le serveur ne regarde pas la version.
- 2026-12-07 : **avis de nouvelle version** (`e5ca587`, serveur seul) : le serveur garde la version du `HELLO` et, juste
  après le `OK` de `LOGIN`/`REGISTER`, pousse `NOTE|...` si elle est plus ancienne que `data/version.txt` (1re ligne la
  version, 2e ligne facultative le message, sinon « New client v1.1: see GitHub releases » ; relu à chaque connexion ;
  `0.1-DEV` jamais averti). Marche donc avec les clients déjà publiés. Piège : le client compte comme courrier toute
  NOTE dont le 5e caractère est `M` (`NEW MAIL`), le serveur décale un tel texte d'une espace. Déployé, `version.txt` =
  1.1 ; vu sur le C64U : un client compilé en 1.0 affiche l'avis dans la barre du menu (« No new mail » juste), le 1.1
  rien. **Bug vu au déploiement** : le C64U connecté a affiché « The Ultimate no longer answers » (arrêt définitif)
  alors que l'UCI était au repos quelques secondes après : une seule commande UCI hors délai suffit (même défaut que
  SDR_C64, `BaseC64/bugs.md`). Correction à faire dans le client : réessayer plusieurs fois avant d'abandonner.
- 2026-12-07 : **correction du blocage UCI** (client, pour la v1.2) : `frozen` n'arrête plus tout. Il oublie l'ancien
  socket (`dead` = 1, on n'y touche plus), affiche « The Ultimate is busy. Please wait... », attend le repos de l'UCI
  (`$DF1C` = `$00` et `$DF1D` = `$C9`, 30 s au plus) puis passe par « Connection lost. Reconnecting... ». Écran
  d'arrêt seulement si l'UCI reste occupée 30 s ou après 5 blocages sans repasser par le menu (`frz`, remis à 0 au
  menu). Essais sur le C64U : 4 redémarrages du serveur connecté, reconnexion en 4-5 s (retard de l'Ultimate pas
  reproduit) ; dépassement forcé (limite de `net_read` mise à 0 une seconde dans la mémoire du C64) : menu revenu en
  2 s, l'ancienne séance coupée par le serveur à la connexion suivante (RST) ; `frz` forcé à 5 puis un dépassement :
  écran d'arrêt.
- 2026-12-07 : **release v1.2** (tag `v1.2`) : reprise après blocage UCI et libellé du chat « F1 next room  F7 back ».
  Essayée sur le C64U (en-tête « v1.2 », F1 de #lobby à #c64, F7 retour au menu). `version.txt` du VPS passé à 1.2 :
  les clients 1.0 et 1.1 voient « New client v1.2: see GitHub releases » après la connexion.
- 2026-12-07 : réponse de Stephan au sujet « Zombie Apocolypse » de diskonnect (message 8, par `deploy/forum.py`) :
  bravo, merci pour le premier sujet d'un membre, excuses pour la coupure, client v1.2 et aide du titre.
- 2026-12-07 : nouveau membre **joef** (sujet « test » dans General). Ses séances montrent aussi des coupures (12:37 nouvelle
  connexion alors que le serveur gardait l'ancienne, 12:39 coupure et reconnexion 7 s après) ; le C64U de l'utilisateur
  aussi à 12:47. **Journal des déconnexions** (`70b804d`, déployé) : `deconnexion IP pseudo vVERSION (cause ; derniere
  commande CMD il y a N s ; N s en tout)`. Causes : fermee par le client, RST du client, inactivite 300 s, aucune
  commande en 20 s, QUIT, connecte ailleurs, trop de connexions de cette IP, ne lit plus, ligne trop longue. Seul le nom
  de la commande est noté (LOGIN et REGISTER portent le mot de passe ; test qui le vérifie). Version nettoyée
  (lettres, chiffres, `.` et `-`). Vu en vrai : `Stephan v1.2 (QUIT ; ...)`.
- 2026-12-07 : version en haut à droite de l'accueil et du menu (`draw_version`, aussi utilisée par l'en-tête des
  écrans intérieurs) : ces deux écrans effaçaient l'en-tête pour le grand logo, la version n'y a jamais été (même en
  v1.0). Vu sur le C64U (captures de l'accueil et du menu). `bbs.prg` de la release v1.2 remplacé (16 324 octets, relu
  identique ; le tag ne bouge pas, ses sources n'ont donc pas ce changement).
- 2026-12-07 : réponse de bienvenue à joef dans son sujet « test » (message 9, par `deploy/forum.py`).
- 2026-12-07 : réponse à bigbee99 dans « SID Jukebox v2.0: SID radio » (merci, compositeurs à chercher avec S).
- 2026-12-07 : journal : `login IP pseudo vVERSION` à chaque connexion à un compte (la ligne `connexion` n'a pas de
  pseudo : le socket s'ouvre avant le LOGIN), version ajoutée à `nouveau compte`, et `sujet N par X (forum F)` /
  `reponse N par X (sujet S)` (numéros seulement, ni titre ni texte ; test qui le vérifie). Déployé (`aa46549`), vu :
  `login ... Stephan v1.2`.
- 2026-12-07 : `deploy/forum.py envoyer PSEUDO "objet" [FICHIER]` (courrier privé, même nettoyage que les messages,
  objet de 1 à 30 caractères, pseudo sans tenir compte de la casse) et `courriers [N]` (reçus par `--auteur`, sans
  les marquer lus). Le destinataire connecté n'a pas de `NOTE` (autre processus) : il voit le non-lu au menu.
  Essayé sur une copie de la base.
- 2026-12-07 : courrier 3 à diskonnect (« Re: updated version » : le client est dans les téléchargements), premier
  envoi par `deploy/forum.py envoyer` ; réponse dans le sujet 6 « test » à arnuph1s et diskonnect (message 13).
- 2026-12-07 : **release v1.3** (tag `v1.3`) : Who's online redemande la liste toutes les 8 s (`WHO_SEC`) tant
  qu'aucune touche n'est tapée (`idle_key_timed`) ; chaque ligne est effacée juste avant d'être réécrite, puis le reste
  sous la liste (pas de clignotement). Essayée sur le C64U contre un serveur local : un second compte connecté depuis
  le PC apparaît puis disparaît sans toucher au C64, 75 s sur l'écran sans coupure, touche = retour au menu, UCI au
  repos (`00 c9`) après Quit. `version.txt` du VPS à 1.3, `bbs.prg` des téléchargements remplacé.
- 2026-12-07 : annonce de la v1.3 dans General (sujet 7 « BBS client v1.3 is out », message 14).
- 2026-12-08 : sujet 8 « Help keep this BBS alive! » dans General (message 15) : BBS expérimental et en
  développement, appel à poster, au chat, aux courriers, aux rapports de bugs et aux suggestions.
- 2026-12-08 : courrier 5 à diskonnect (« Re: updated version ») : merci, ses idées ont donné l'avis de mise à
  jour et `bbs.prg` dans les téléchargements, renvoi vers le sujet 8.

## Reste à faire (au 2026-12-03)
- Éditeur du scroller du jukebox dans le BBS (entrée de menu ; point d'entrée local dans `web.py` du jukebox) : proposé,
  l'utilisateur ne veut rien dans la mémoire du jukebox (pas de v2.1).
- ~~Relecture sécurité ; mise en ligne ; dépôt GitHub et release v1.0~~ (faits le 2026-12-03).
- Captures du menu, d'un forum et du chat pour le README, quand il y aura de la vie sur le BBS (il faut un compte).
- À chaque release du client : mettre `~/bbs/data/version.txt` à la nouvelle version, et remplacer `bbs.prg` dans les
  téléchargements (`deploy/fichier.sh bbs.prg "BBS client vX.Y (boombass)" bbs.prg`, ajouté en v1.2 le 2026-12-07 à la
  demande de diskonnect).
- Coupures des membres : lire les causes dans le journal (`journalctl --user -u bbs | grep deconnexion`).
- ~~Who's online en temps réel~~ (fait en v1.3, 2026-12-07).
- Prochaine version du client : indiquer que les heures sont en UTC (forums, sujets, courriers), choix confirmé par
  l'utilisateur le 2026-12-07 (membres de plusieurs fuseaux). Par exemple « UTC » à côté des dates ou dans un en-tête.
- Prochaine release : à faire pour tout changement du client (v1.3 publiée le 2026-12-07).
