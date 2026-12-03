# BBS C64 : spécification (brouillon du 2026-11-28)

Nom : **boombass.net** (décidé le 2026-11-28). Dossier : `~/Projet_C64/BBS_C64`.

## 1. Idée

Un BBS moderne pour C64 Ultimate : **client maison en assembleur** sur le C64U, **serveur Python** sur le VPS
(boombass). Contrairement à un BBS telnet, le serveur envoie des **données** (listes, messages, lignes de chat) et
c'est le C64 qui dessine l'interface : menus au curseur, éditeur local, défilement, notifications.

## 2. Décisions prises (utilisateur, 2026-11-28)

- **B1** Fonctions de la v1 : forums + messages privés, chat en direct, fichiers téléchargés vers la SD.
- **B2** Comptes : pseudo + mot de passe, créés depuis le C64 ; identifiants gardés sur la SD (connexion automatique).
- **B3** Telnet : plus tard. Le serveur est découpé pour qu'un accès telnet PETSCII soit ajoutable sans tout refaire.
- **B4** Interface en anglais.
- **B5** Majuscules + minuscules (ex-P1). Jeu de caractères minuscule du C64 ou police maison à trancher ; le serveur
  convertit UTF-8 ↔ ASCII (accents ramenés à la lettre de base, comme `texte.vers_c64` de RetD).
- **B6** Serveur sur boombass (ex-D2), nouveau port à choisir, sans toucher à 6464 (belote), 6474 (jukebox), 8888
  (icecast). Port prévu : 6480. Nom DNS dédié éventuel plus tard.
- **B7** Mot de passe en clair sur le réseau (ex-P4), avec un avertissement à la création du compte ; haché (scrypt) côté serveur.

## 3. Ce qu'on réutilise

- Client jukebox v2.0 (`SidJukebox_C64/jukebox/c64/src/`) : `net.asm` (UCI, ouverture par nom d'hôte, reprise
  après panne), écran d'accueil (logo géant), Kick Assembler + `make deploy`.
- My SID Jukebox : routine `exec` de l'UCI DOS (écriture de fichiers sur SD/USB, `/Temp`).
- Serveur : cadre asyncio du jukebox/belote (limites par IP, RST à la reconnexion, service systemd durci, Caddy).
- Base : `BaseC64/ultimate.md` (règles de sûreté UCI), `fiches/reseau-protocole.md`.

## 4. Protocole

Détail complet : `docs/protocole.md` (version 1, 2026-11-28). Résumé de la conception :

- TCP, texte par lignes terminées par LF (cadre commun des projets). Longueur maximale à fixer (le cadre dit 64
  octets ; les messages de forum demandent des blocs multi-lignes : voir P2).
- **Une connexion permanente** pendant la session (contrairement au jukebox) : nécessaire pour le chat et les
  notifications. Les lectures UCI ne bloquent pas (« NO DATA: 11 ») : le client interroge le socket dans sa boucle.
- Le serveur peut envoyer des messages **non sollicités** (`NOTIFY`, `CHAT`) : le client doit les accepter à tout
  moment, même au milieu d'une réponse attendue → préfixe de type sur chaque ligne.
- Maintien de connexion : `PING` périodique, déconnexion après inactivité, reconnexion automatique + reconnexion
  du compte.
- Ébauche des commandes : `HELLO <version>`, `LOGIN`, `REGISTER`, `FORUMS`, `TOPICS <forum> <page>`,
  `READ <topic> <page>`, `POST`, `REPLY`, `MAIL`, `SEND`, `WHO`, `CHAT JOIN/SAY/LEAVE`, `FILES`, `GET <fichier>`, `QUIT`.

## 5. Écrans du client (premier jet)

1. Accueil (logo) → connexion automatique ou écran LOGIN/REGISTER.
2. Menu principal : Forums, Mail (n nouveaux), Chat, Files, Who's online, Logoff.
3. Listes au curseur (forums, sujets, messages, fichiers), pages suivante/précédente.
4. Lecteur de message (défilement), éditeur plein écran local (envoi d'un bloc).
5. Chat : zone de lignes qui défile + ligne de saisie en bas.
6. Barre d'état en bas : pseudo, notifications (« 2 NEW MAIL », « BOB JOINED CHAT »).

## 6. Sécurité et modération (serveur)

- Mots de passe : hachés côté serveur (scrypt de la bibliothèque standard), jamais en clair dans les journaux.
  **Pas de TLS** entre le C64 et le serveur : le mot de passe circule en clair (P4).
- Limites : connexions par IP, commandes/min, taille des messages, comptes créés par IP et par jour.
- Mots bannis, IP bannies (comme la page du jukebox), commandes de modération pour un compte « sysop ».
- Fichiers : liste blanche gérée par le sysop (pas de dépôt par les utilisateurs en v1), noms ramenés à un
  alphabet sûr côté client avant l'écriture sur la SD.
- Aucun eval/exec ; requêtes SQL paramétrées.

## 7. Points ouverts

- **D3** Musique SID d'ambiance dans le client (mémoire, réseau pendant la lecture : règle 6 de `ultimate.md`).
- **P2** Transfert des textes longs (messages, fichiers) : blocs de lignes avec fin `.` ou longueur annoncée ; débit
  et reprise. Taille maximale d'un message (mémoire du client).
- **P3** Carte mémoire du client (code, tampons de chat/messages, éditeur) ; Kick Assembler.
- **P6** Tests : banc VICE impossible pour l'UCI → serveur local + C64U (port de test 6464 en local, comme SIDBox2),
  client PC en Python pour tester le serveur seul.

## 8. Étapes proposées

1. ~~Protocole + serveur Python + tests~~ **fait le 2026-11-28** : `server/` (comptes, forums, courrier, chat,
   fichiers), 14 tests pytest de bout en bout par TCP. Test à la main : `nc localhost 6464`.
2. ~~Client C64 : connexion, login, menu, chat~~ **fait le 2026-11-28** (`c64/`, Kick Assembler, `build/bbs.prg` 6,4 Ko,
   v0.1). Vérifié sur le C64U face au serveur local (port 6464) : création de compte, mauvais mot de passe, login,
   qui est en ligne, chat avec un client PC (envoi, réception, arrivées, coupure aux mots, historique), changement de
   salle F1, retour F7, déconnexion propre Q (UCI au repos), reconnexion et reconnexion du compte automatiques après
   un arrêt du serveur, coupure « connecté ailleurs ». Non vérifié : PING de maintien après 5 min sans activité.
   Frappe simulée : `c64/tools/tape.py`.
3. ~~Forums et messages privés~~ **fait le 2026-11-28** (client v0.1, 11,6 Ko ; `c64/src/forums.asm`). Listes à curseur
   (haut/bas, RETURN, gauche/droite = pages), visionneuse (haut/bas, ESPACE = page), éditeur « machine à écrire »
   (on tape à la fin, RETURN, DEL remonte, coupure aux mots à 38 caractères, F1 envoie, F7 abandonne avec
   confirmation). Vérifié sur le C64U : liste des forums, nouveau sujet, réponse (affichée sur la dernière page :
   `READ|id|0` ajouté au serveur), pages de sujets 1/2, défilement d'un sujet de 60 lignes, courrier (envoi,
   notification, étoile non lu, lecture, réponse « Re: », effacement, compteur du menu). F7 ne déconnecte plus
   au menu (seul Q). Limite connue : pas de déplacement du curseur dans l'éditeur (correction = DEL).
4. ~~Fichiers vers la SD~~ **fait le 2026-11-28** (`c64/src/files.asm`, client 13,4 Ko). Menu D = Downloads ; écriture
   au fil de l'eau (64 octets par WRITE_DATA, cible DOS `$01`) dans `/SD/BBS` (sinon `/USB0/BBS` sur un 1541 Ultimate-II+, puis `/USB1/BBS`), dossier créé par
   CREATE_DIR `$16` (vérifié), fichier écrasé s'il existe (attribut `$0A`), taille et somme vérifiées. Vérifié sur le
   C64U : 34 o et 13 365 o identiques relus par FTP, ~7,7 s pour 13 Ko (~1,7 Ko/s), écrasement, fichier > 64 Ko
   masqué par le serveur. P5 réglé : dossier fixe `BBS` à la racine de la SD.
4 bis. **Connexion automatique** (B2) **faite le 2026-11-28** : après une connexion par l'accueil, question « Log in
   automatically on this C64? » ; Y écrit `/SD/BBS/bbs.cfg` (`pseudo|motdepasse`, en clair, dit à l'écran). Au démarrage :
   « Logging in as … » 2 s (une touche = accueil), puis connexion seule ; refus du serveur = accueil avec le message.
   Accueil : « 4 Forget saved login » (fichier vidé). Vérifié sur le C64U (fichier relu par FTP, les trois cas).
   Thème (style SID Jukebox), titre « BBS » géant + « boombass.net », chiffres 1-9 dans les menus et les listes : faits.
5. **Pannes : faites le 2026-11-28** (proxy `c64/tools/panne.py`, banc `c64/tools/essai.sh`, C64U + serveur local).
   Toutes réussies, le C64 revient seul au menu sans blocage de l'UCI : connexion (FIN/RST à l'acceptation, FIN et
   silence à HELLO, RST et silence au LOGIN, enchaînés : 42 s), réponses coupées (FORUMS FIN/muet, TOPICS muet, READ RST),
   chat (RST à SAY, JOIN muet), envoi d'un sujet coupé (aucun sujet à moitié en base), téléchargement coupé (FIN, muet)
   puis téléchargement complet identique, serveur arrêté puis relancé, réponse au compte-gouttes (réussit), ligne de
   300 octets sans fin de ligne (seul le 1er élément de la liste est perdu). Silence = détecté en 10 s, socket fermé par
   le C64. Corrigé pendant les essais : listes tolérantes (seules END/ERR les terminent), reconnexion espacée 3 s, 10 s,
   puis 20 s. Constat : juste après une salve d'une quinzaine de reconnexions, le FTP de l'Ultimate échouait (connexion
   de données coupée) tant que le BBS était connecté ; revenu seul en une minute environ (sockets en cours de libération).
   Endurance au repos : 6 min 20 s sans toucher au C64 (le serveur coupe après 5 min de silence) : 6 PING (un par
   minute), aucune déconnexion, toujours au menu.
5 bis. Faits le 2026-12-03 : relecture sécurité du serveur (6 trous corrigés, voir HISTORY.md) et mise en ligne sur le VPS
   (port 6480, service systemd utilisateur durci, `deploy/deployer.sh`). Restent : éditeur du scroller du jukebox
   (menu 7, via un point d'entrée local de web.py ; en suspens). Dépôt GitHub et release v1.0 : faits le 2026-12-03.
