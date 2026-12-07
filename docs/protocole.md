# Protocole du BBS boombass.net (version 1)

TCP, texte ASCII, **une ligne par message terminée par LF** (CR ignoré). Champs séparés par `|`.
Le caractère `|` n'apparaît jamais dans un texte : le serveur le remplace par `/`.
Test à la main : `nc localhost 6480`.

## Règles générales

- Le client parle le premier (`HELLO`). Le serveur n'envoie rien avant.
- **Chaque commande reçoit exactement une réponse** : `OK|...`, `ERR|CODE|message`, ou une liste terminée par
  `END|...`. Le client peut donc attendre « la » réponse de sa commande.
- **Messages non sollicités** (`CHAT`, `NOTE`, `BYE`) : ils peuvent arriver à tout moment **entre** deux lignes de
  réponse… sauf au milieu d'une liste ou d'un texte : une réponse est toujours envoyée d'un bloc. Le client les traite
  dès qu'il les lit, puis continue d'attendre sa réponse.
- Commande insensible à la casse (premier champ seulement).
- Ligne reçue : 160 octets maximum, sinon `ERR|TOOLONG|...` et la ligne est ignorée.
- Dates en UTC : `AAAA-MM-JJ HH:MM`.

## Alphabet

Sur le fil : ASCII 32-126 **sauf** ``{ } | ~ \ ^ _ ` `` (absents du jeu minuscule du C64). Le serveur ramène tout texte
reçu ou stocké à cet alphabet : accents enlevés (é → e), guillemets typographiques → `"`, `{`→`(`, `}`→`)`, `|`/`\`→`/`,
`~`/`_`→`-`, `^`/`` ` ``→`'`, le reste → `?`.

## Limites

| Élément | Limite |
|---|---|
| Pseudo | 3-12 caractères, lettres, chiffres, `-` ; unique sans tenir compte de la casse |
| Mot de passe | 6-16 caractères imprimables (minimum pour les comptes créés depuis le 2026-12-03 ; avant : 4), sans `|` (circule **en clair**) |
| Titre de sujet, objet de courrier | 1-30 caractères |
| Ligne de texte (`B`) | 38 caractères (le serveur coupe les lignes plus longues aux mots) |
| Texte d'un message | 1-100 lignes |
| Phrase de chat | 1-72 caractères |

## Erreurs

`ERR|CODE|message lisible`. Codes : `UNKNOWN` (commande inconnue), `PARAM` (paramètres faux), `TOOLONG`,
`NOAUTH` (connexion au compte nécessaire), `BADLOGIN` (pseudo ou mot de passe faux), `TAKEN` (pseudo pris),
`NOTFOUND`, `LIMIT` (trop de requêtes/comptes/essais/messages : attendre), `STATE` (commande impossible
maintenant), `BANNED`, `SERVER` (erreur interne, la connexion reste ouverte). Les nombres sont des entiers 32 bits
(`PARAM` au-delà).

## Commandes

### Connexion

| Client | Réponse |
|---|---|
| `HELLO|client|version` | `OK|boombass.net|1|<utilisateurs en ligne>` |
| `REGISTER|pseudo|motdepasse` | `OK|pseudo` (le compte est créé **et** connecté) |
| `LOGIN|pseudo|motdepasse` | `OK|pseudo|<courriers non lus>` |
| `PING` | `PONG` |
| `QUIT` | `BYE|reason` puis fermeture par le serveur |

Toutes les commandes suivantes demandent d'être connecté (`ERR|NOAUTH` sinon).
Une connexion au même compte depuis ailleurs coupe l'ancienne (`BYE|LOGGED IN ELSEWHERE`, puis RST).

### Forums

| Client | Réponse |
|---|---|
| `FORUMS` | `F|id|sujets|date du dernier message|nom` … `END` |
| `TOPICS|forum|page` | `T|id|réponses|auteur|date|titre` … `END|page|pages` (9 sujets par page, plus récent d'abord) |
| `READ|sujet|page` | `T|...` (en-tête du sujet), puis pour chaque message `P|id|auteur|date` suivi de ses lignes `B|texte`, puis `END|page|pages` (5 messages par page ; page 0 = dernière page) |
| `POST|forum|titre` + texte | `OK|id du sujet` |
| `REPLY|sujet` + texte | `OK|id du message` |

**Envoi d'un texte** (après `POST`, `REPLY`, `SEND`) : le client envoie ses lignes `B|texte` puis `END` ; le serveur
ne répond qu'après `END`. `ABORT` à la place de `END` annule (`OK`). Pendant un texte, seuls `B`, `END`, `ABORT` et
`PING` sont acceptés ; une ligne vide est `B|`. Un refus (`NOTFOUND`, `PARAM`, `LIMIT`…) arrive lui aussi
après `END`, jamais juste après l'en-tête. Au-delà de 200 lignes `B`, les suivantes sont ignorées (`TOOLONG` à `END`).

### Courrier (messages privés)

| Client | Réponse |
|---|---|
| `MAIL|page` | `M|id|lu (0/1)|expéditeur|date|objet` … `END|page|pages` (9 par page, plus récent d'abord) |
| `MREAD|id` | `M|...` puis `B|texte` … `END` (le courrier passe à « lu ») |
| `SEND|destinataire|objet` + texte | `OK` ; le destinataire connecté reçoit `NOTE|NEW MAIL FROM pseudo` |
| `MDEL|id` | `OK` |

### Chat

| Client | Réponse |
|---|---|
| `ROOMS` | `R|nom|présents` … `END` |
| `JOIN|salle` | `C|pseudo|texte` (10 dernières phrases) … `END` ; quitte la salle précédente |
| `SAY|texte` | `OK` ; tous les présents, **expéditeur compris**, reçoivent `CHAT|pseudo|texte` |
| `LEAVE` | `OK` |

Arrivées et départs : `CHAT|*|bob joined` / `CHAT|*|bob left` (`*` n'est jamais un pseudo).

### Qui est là, fichiers

| Client | Réponse |
|---|---|
| `WHO` | `U|pseudo|lieu` … `END` (lieu : `menu`, `chat:salle`) |
| `FILES|page` | `D|id|taille|nom|description` … `END|page|pages` (9 par page) |
| `GET|id` | `X|hex` (64 octets par ligne, 128 chiffres hexadécimaux majuscules) … `END|taille|somme` |

`somme` = somme de tous les octets modulo 65536, en décimal. Les fichiers sont choisis par le sysop (dossier `files/`
du serveur, index `files/index.txt` : `nom|description` par ligne). Noms : 1-16 caractères `a-z 0-9 . -` ; 65 535 octets au plus (les autres ne sont pas proposés).

### Non sollicités (serveur → client)

| Ligne | Sens |
|---|---|
| `CHAT|pseudo|texte` | phrase dans la salle où l'on est |
| `NOTE|texte` | notification à afficher dans la barre d'état (38 caractères). Juste après le `OK` de `LOGIN` ou `REGISTER`, si la version du `HELLO` est plus ancienne que celle de `version.txt` : avis de nouvelle version. Un texte dont le 5e caractère est `M` est compté comme un courrier par le client v1.x (`NEW MAIL`) : le serveur le décale d'une espace |
| `BYE|raison` | le serveur va fermer la connexion (ne plus rien écrire, ne pas fermer le socket) |

## Délais et limites anti-abus (serveur)

- Première commande sous 20 s ; inactivité maximale 300 s (le client envoie `PING` toutes les 60 s s'il n'a rien
  d'autre à dire) ; fermeture par RST.
- 6 connexions par IP (la plus ancienne est coupée par RST), 200 au total ; 30 nouvelles connexions par IP et par
  minute (au-delà : RST dès l'acceptation).
- 60 commandes par minute (les lignes `B` ne comptent pas), 1 phrase de chat par seconde en moyenne (rafale 5).
- Sujets, réponses et courriers : 10 d'affilée par compte, puis 60 par heure (le compteur survit aux reconnexions).
- Un client qui ne lit plus est coupé (plus de 256 Ko en attente, ou tampon non vidé en 120 s).
- 3 créations de compte par IP et par 24 h ; 5 échecs de connexion par IP par 10 min (une tentative compte dès
  son début) ; 2 calculs scrypt à la fois sur tout le serveur.
- `banned_ips.txt`, `banned_words.txt` (mots remplacés par des `*`).
- `version.txt` (facultatif) : 1re ligne, dernière version du client (`1.2`) ; 2e ligne facultative, le message (sinon
  « New client v1.2: see GitHub releases »). Relu à chaque connexion ; une version non numérique (`0.1-DEV`) n'est
  jamais avertie.
