"""Serveur du BBS boombass.net (protocole : docs/protocole.md).

asyncio, bibliothèque standard seulement. Une `Session` par connexion ; le `Hub` tient la base,
les sessions, les salles de chat et les limites.
"""

from __future__ import annotations

import asyncio
import collections
import logging
import os
import socket
import struct
import time
from dataclasses import dataclass, field

from . import db as dbm
from .texte import (NOM_FICHIER, censurer, couper, mot_de_passe_valide, nettoyer, pseudo_valide)

log = logging.getLogger("bbs")

PROTO = 1
NOM_BBS = "boombass.net"
LARGEUR = 38          # caractères par ligne de texte B
LIGNES_MAX = 100      # lignes par message
TITRE_MAX = 30
CHAT_MAX = 72
LIGNE_MAX = 160       # octets par ligne reçue
SALLES = ["lobby", "c64", "sid"]
HISTO_CHAT = 10
PAR_PAGE_SUJETS = 9           # listes numérotées 1-9 sur le C64
PAR_PAGE_MESSAGES = 5
PAR_PAGE_COURRIER = 9
PAR_PAGE_FICHIERS = 9
OCTETS_PAR_X = 64
TAILLE_FICHIER_MAX = 65535  # le C64 compte les octets sur 16 bits
LIGNES_B_MAX = 2 * LIGNES_MAX  # lignes B reçues par texte, au-delà elles sont ignorées
TAMPON_MAX = 256 * 1024     # octets en attente d'envoi : au-delà, le client ne lit plus, on coupe
DELAI_ENVOI = 120.0         # secondes pour vider le tampon (un GET de 64 Ko prend ~40 s sur le C64U)


@dataclass
class Reglages:
    db: str = "bbs.db"
    dossier: str = "."               # banned_ips.txt, banned_words.txt, version.txt, files/
    premiere_commande: float = 20.0
    inactivite: float = 300.0
    par_ip: int = 6
    total: int = 200
    commandes_min: int = 60
    comptes_ip_jour: int = 3
    echecs_ip: int = 5
    echecs_fenetre: float = 600.0
    connexions_ip_min: int = 30      # nouvelles connexions par IP et par minute
    messages_rafale: int = 10        # sujets, réponses et courriers d'affilée par compte...
    messages_par_heure: int = 60     # ... puis ce débit
    hachages: int = 2                # calculs scrypt simultanés (16 Mo chacun)


class Seau:
    """Seau à jetons : `debit` jetons par seconde, `rafale` au plus."""

    def __init__(self, debit: float, rafale: float):
        self.debit, self.rafale = debit, rafale
        self.jetons, self.t = rafale, time.monotonic()

    def prendre(self) -> bool:
        now = time.monotonic()
        self.jetons = min(self.rafale, self.jetons + (now - self.t) * self.debit)
        self.t = now
        if self.jetons >= 1:
            self.jetons -= 1
            return True
        return False


class Fenetre:
    """Compte des événements par clé sur une fenêtre glissante."""

    def __init__(self, duree: float):
        self.duree = duree
        self.ev: dict[str, collections.deque] = collections.defaultdict(collections.deque)

    def nombre(self, cle: str) -> int:
        d, limite = self.ev[cle], time.monotonic() - self.duree
        while d and d[0] < limite:
            d.popleft()
        return len(d)

    def ajouter(self, cle: str) -> None:
        self.ev[cle].append(time.monotonic())

    def retirer(self, cle: str) -> None:
        """Annule le dernier `ajouter` (tentative réservée puis réussie)."""
        if self.ev[cle]:
            self.ev[cle].pop()


def lire_liste(chemin: str) -> list[str]:
    try:
        with open(chemin, encoding="utf-8") as f:
            return [l.strip() for l in f if l.strip() and not l.startswith("#")]
    except FileNotFoundError:
        return []


def version_num(texte: str) -> tuple[int, ...] | None:
    """« 1.10 » → (1, 10) ; None si ce n'est pas une version de release (« 0.1-DEV », vide…)."""
    morceaux = texte.split(".")
    if not 1 <= len(morceaux) <= 4 or not all(m.isdigit() and len(m) <= 4 for m in morceaux):
        return None
    return tuple(int(m) for m in morceaux)


def couper_rst(writer: asyncio.StreamWriter) -> None:
    """Ferme par un RST (SO_LINGER à 0) : l'Ultimate libère alors son socket (BaseC64/ultimate.md).

    abort() et non close() : close() attend que le tampon d'envoi se vide, ce qui n'arrive jamais
    si le client ne lit plus (la session restait alors comptée indéfiniment).
    """
    sock = writer.get_extra_info("socket")
    if sock is not None:
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        except OSError:
            pass
    writer.transport.abort()


def entier(texte: str) -> int:
    """Entier d'un paramètre, borné à 32 bits (SQLite lève OverflowError au-delà de 64)."""
    n = int(texte)
    if not -2 ** 31 <= n < 2 ** 31:
        raise ValueError
    return n


def erreur(code: str, texte: str) -> list[str]:
    return [f"ERR|{code}|{texte}"]


class Hub:
    def __init__(self, reglages: Reglages):
        self.r = reglages
        self.base = dbm.Base(reglages.db)
        self.sessions: list[Session] = []                 # ordre d'arrivée
        self.salles: dict[str, set[Session]] = {s: set() for s in SALLES}
        self.histo: dict[str, collections.deque] = {s: collections.deque(maxlen=HISTO_CHAT) for s in SALLES}
        self.comptes_ip = Fenetre(86400)
        self.echecs_ip = Fenetre(reglages.echecs_fenetre)
        self.connexions_ip = Fenetre(60)
        self.messages: dict[int, Seau] = {}              # par compte : survit aux reconnexions
        self.hachage = asyncio.Semaphore(reglages.hachages)

    async def hacher(self, fonction, *args):
        """scrypt dans un fil, au plus `hachages` à la fois (mémoire et CPU bornés)."""
        async with self.hachage:
            return await asyncio.to_thread(fonction, *args)

    def peut_poster(self, uid: int) -> bool:
        seau = self.messages.get(uid)
        if seau is None:
            seau = self.messages[uid] = Seau(self.r.messages_par_heure / 3600, self.r.messages_rafale)
        return seau.prendre()

    def chemin(self, nom: str) -> str:
        return os.path.join(self.r.dossier, nom)

    def mots_bannis(self) -> list[str]:
        return lire_liste(self.chemin("banned_words.txt"))

    def ip_bannie(self, ip: str) -> bool:
        return ip in lire_liste(self.chemin("banned_ips.txt"))

    def en_ligne(self) -> list[Session]:
        return [s for s in self.sessions if s.compte]

    def session_de(self, uid: int) -> Session | None:
        return next((s for s in self.sessions if s.compte and s.compte.id == uid), None)

    def texte(self, t: str) -> str:
        return censurer(nettoyer(t), self.mots_bannis())

    def avis_version(self, version_client: str) -> list[str]:
        """NOTE à pousser après la connexion si le client est plus ancien que la version de version.txt.

        version.txt : 1re ligne = dernière version du client (« 1.2 »), 2e ligne facultative = le message.
        """
        lignes = lire_liste(self.chemin("version.txt"))
        derniere = version_num(lignes[0]) if lignes else None
        client = version_num(version_client)
        if derniere is None or client is None or client >= derniere:
            return []
        texte = nettoyer(lignes[1]) if len(lignes) > 1 else ""
        texte = (texte or f"New client v{lignes[0]}: see GitHub releases")[:LARGEUR]
        if texte[4:5] == "M":       # « NOTE|xxxxM » : le client v1.x le prendrait pour un courrier (NEW MAIL)
            texte = " " + texte[:LARGEUR - 1]
        return [f"NOTE|{texte}"]

    # --- connexions --------------------------------------------------------
    async def connexion(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        ip = (writer.get_extra_info("peername") or ("?",))[0]
        if (self.ip_bannie(ip) or len(self.sessions) >= self.r.total
                or self.connexions_ip.nombre(ip) >= self.r.connexions_ip_min):
            couper_rst(writer)
            return
        self.connexions_ip.ajouter(ip)
        meme_ip = [s for s in self.sessions if s.ip == ip]
        if len(meme_ip) >= self.r.par_ip:
            meme_ip[0].fermer(rst=True, cause="trop de connexions de cette IP")
        s = Session(self, ip, writer)
        self.sessions.append(s)
        log.info("connexion %s", ip)
        try:
            await s.boucle(reader)
        except ConnectionResetError:
            s.noter("RST du client")
        except (ConnectionError, asyncio.IncompleteReadError) as e:
            s.noter(type(e).__name__)
        finally:
            self.oublier(s)
            s.fermer(rst=not s.ferme_proprement)
            log.info("deconnexion %s %s %s", ip, s.compte.nick if s.compte else "-", s.bilan())

    def oublier(self, s: Session) -> None:
        if s in self.sessions:
            self.sessions.remove(s)
        self.quitter_salle(s)

    # --- chat --------------------------------------------------------------
    def diffuser(self, salle: str, ligne: str, *, histo: str | None = None) -> None:
        if histo is not None:
            self.histo[salle].append(histo)
        for s in list(self.salles[salle]):
            s.pousser([ligne])

    def quitter_salle(self, s: Session) -> None:
        if s.salle:
            salle, s.salle = s.salle, None
            self.salles[salle].discard(s)
            if s.compte:
                self.diffuser(salle, f"CHAT|*|{s.compte.nick} left")


class Session:
    def __init__(self, hub: Hub, ip: str, writer: asyncio.StreamWriter):
        self.hub, self.ip, self.w = hub, ip, writer
        self.compte: dbm.Compte | None = None
        self.salle: str | None = None
        self.texte_en_cours: dict | None = None      # POST/REPLY/SEND en attente de END
        self.commandes = Seau(hub.r.commandes_min / 60, hub.r.commandes_min)
        self.chat = Seau(1.0, 5)
        self.ferme = False
        self.ferme_proprement = False
        self.version = ""                            # version annoncée par HELLO
        self.cause: str | None = None                # pourquoi la session s'est fermée (journal)
        self.debut = self.recu = time.monotonic()    # début, dernière ligne reçue
        self.derniere_cmd = "-"                      # nom seulement : jamais les paramètres (mots de passe)

    def noter(self, cause: str) -> None:
        if self.cause is None:
            self.cause = cause

    def version_journal(self) -> str:
        """Version annoncée, nettoyée pour le journal (lettres, chiffres, « . » et « - »)."""
        return "v" + ("".join(c for c in self.version if c.isalnum() or c in ".-")[:16] or "?")

    def bilan(self) -> str:
        """Pour la ligne « deconnexion » du journal."""
        now = time.monotonic()
        return (f"{self.version_journal()} ({self.cause or '?'} ; derniere commande {self.derniere_cmd} il y a "
                f"{now - self.recu:.0f} s ; {now - self.debut:.0f} s en tout)")

    # --- envoi -------------------------------------------------------------
    def pousser(self, lignes: list[str]) -> None:
        """Envoie un bloc de lignes d'un seul write : jamais rien intercalé au milieu."""
        if self.ferme or not lignes:
            return
        self.w.write(("\n".join(lignes) + "\n").encode("ascii", "replace"))
        if self.w.transport.get_write_buffer_size() > TAMPON_MAX:
            log.info("client qui ne lit plus %s", self.ip)
            self.hub.oublier(self)
            self.fermer(rst=True, cause="ne lit plus (tampon plein)")

    async def vider(self) -> bool:
        """Attend que le client ait lu ; False s'il ne lit plus."""
        try:
            await asyncio.wait_for(self.w.drain(), DELAI_ENVOI)
            return True
        except asyncio.TimeoutError:
            return False

    def fermer(self, rst: bool, cause: str | None = None) -> None:
        if cause:
            self.noter(cause)
        if self.ferme:
            return
        self.ferme = True
        if rst:
            couper_rst(self.w)
        else:
            self.w.close()

    # --- boucle ------------------------------------------------------------
    async def boucle(self, reader: asyncio.StreamReader) -> None:
        delai = self.hub.r.premiere_commande
        while not self.ferme:
            try:
                brut = await asyncio.wait_for(reader.readline(), delai)
            except asyncio.TimeoutError:
                self.noter(f"aucune commande en {delai:.0f} s" if delai == self.hub.r.premiere_commande
                           and self.derniere_cmd == "-" else f"inactivite {delai:.0f} s")
                return
            except ValueError:             # ligne au-delà de la limite du StreamReader
                self.noter("ligne trop longue")
                return
            if not brut:
                self.noter("fermee par le client")
                return
            self.recu = time.monotonic()
            delai = self.hub.r.inactivite
            if len(brut) > LIGNE_MAX:
                self.pousser(erreur("TOOLONG", "line too long"))
                continue
            ligne = brut.decode("utf-8", "replace").rstrip("\r\n")
            reponse = await self.traiter(ligne)
            if self.ferme:
                return
            self.pousser(reponse)
            if not await self.vider():
                self.noter(f"ne lit plus ({DELAI_ENVOI:.0f} s)")
                return

    async def traiter(self, ligne: str) -> list[str]:
        champs = ligne.split("|")
        cmd = champs[0].upper()
        args = champs[1:]
        if cmd.isalpha() and len(cmd) <= 8:
            self.derniere_cmd = cmd

        if self.texte_en_cours is not None:
            return self.ligne_de_texte(cmd, ligne)

        if not self.commandes.prendre():
            return erreur("LIMIT", "too many commands, slow down")

        fonction = COMMANDES.get(cmd)
        if fonction is None:
            return erreur("UNKNOWN", "unknown command")
        nom, besoin_compte = fonction
        if besoin_compte and not self.compte:
            return erreur("NOAUTH", "please log in")
        try:
            return await getattr(self, nom)(args)
        except (ValueError, IndexError, OverflowError):
            return erreur("PARAM", "bad parameters")
        except (ConnectionError, asyncio.CancelledError):
            raise
        except Exception:
            log.exception("commande %r de %s", cmd, self.ip)
            return erreur("SERVER", "server error")

    # --- textes multi-lignes -----------------------------------------------
    def ligne_de_texte(self, cmd: str, ligne: str) -> list[str]:
        t = self.texte_en_cours
        if cmd == "B":
            t["recues"] += 1
            if t["recues"] > LIGNES_B_MAX or len(t["lignes"]) > LIGNES_MAX:
                t["trop"] = True                    # rien de plus en mémoire
                return []
            texte = ligne[2:] if len(ligne) > 1 else ""
            for morceau in couper(self.hub.texte(texte), LARGEUR):
                t["lignes"].append(morceau)
            if len(t["lignes"]) > LIGNES_MAX:
                t["trop"] = True
            return []
        if cmd == "PING":
            return ["PONG"]
        if cmd == "ABORT":
            self.texte_en_cours = None
            return ["OK"]
        if cmd == "END":
            self.texte_en_cours = None
            lignes = t["lignes"]
            while lignes and not lignes[-1]:
                lignes.pop()
            if t["refus"]:
                return t["refus"]
            if t["trop"]:
                return erreur("TOOLONG", f"max {LIGNES_MAX} lines")
            if not lignes:
                return erreur("PARAM", "empty message")
            if not self.hub.peut_poster(self.compte.id):
                return erreur("LIMIT", "too many messages, wait a little")
            return t["fin"]("\n".join(lignes))
        return erreur("STATE", "send B lines, then END or ABORT")

    def attendre_texte(self, fin=None, refus: list[str] | None = None) -> list[str]:
        """Le client envoie toujours son texte avant de lire la réponse (protocole) : un refus
        (`refus`) est donc gardé jusqu'à END, sinon le dialogue serait décalé."""
        self.texte_en_cours = {"lignes": [], "fin": fin, "refus": refus, "recues": 0, "trop": False}
        return []

    # --- connexion au compte -----------------------------------------------
    async def c_hello(self, args):
        self.version = args[1][:16] if len(args) > 1 else ""
        return [f"OK|{NOM_BBS}|{PROTO}|{len(self.hub.en_ligne())}"]

    async def c_ping(self, args):
        return ["PONG"]

    async def c_quit(self, args):
        self.pousser(["BYE|goodbye"])
        await self.vider()
        self.ferme_proprement = True
        self.hub.oublier(self)
        self.fermer(rst=False, cause="QUIT")
        return []

    async def c_register(self, args):
        nick, mdp = args[0], args[1]
        if self.compte:
            return erreur("STATE", "already logged in")
        if not pseudo_valide(nick) or not mot_de_passe_valide(mdp):
            return erreur("PARAM", "nick 3-12 letters/digits/-, password 6-16")
        if self.hub.comptes_ip.nombre(self.ip) >= self.hub.r.comptes_ip_jour:
            return erreur("LIMIT", "too many new accounts today")
        if self.hub.base.compte(nick):
            return erreur("TAKEN", "nick already taken")
        self.hub.comptes_ip.ajouter(self.ip)        # réservé avant le calcul : pas de course
        sel = dbm.nouveau_sel()
        h = await self.hub.hacher(dbm.hacher, mdp, sel)
        compte = self.hub.base.creer_compte(nick, sel, h) if not self.ferme else None
        if compte is None:
            self.hub.comptes_ip.retirer(self.ip)
            return erreur("TAKEN", "nick already taken")
        self.compte = compte
        log.info("nouveau compte %s (%s) %s", nick, self.ip, self.version_journal())
        return [f"OK|{compte.nick}"] + self.hub.avis_version(self.version)

    async def c_login(self, args):
        nick, mdp = args[0], args[1]
        if self.compte:
            return erreur("STATE", "already logged in")
        if self.hub.echecs_ip.nombre(self.ip) >= self.hub.r.echecs_ip:
            return erreur("LIMIT", "too many failed logins, wait 10 minutes")
        trouve = self.hub.base.secret(nick) if pseudo_valide(nick) else None
        sel, h = (trouve[1], trouve[2]) if trouve else (b"0" * 16, b"")
        self.hub.echecs_ip.ajouter(self.ip)        # compté avant le calcul, retiré si c'est bon
        ok = await self.hub.hacher(dbm.verifier, mdp, sel, h)   # même coût si le pseudo n'existe pas
        if not trouve or not ok:
            return erreur("BADLOGIN", "wrong nick or password")
        self.hub.echecs_ip.retirer(self.ip)
        if self.ferme:                             # coupée pendant le calcul : ne pas évincer l'autre
            return []
        compte = trouve[0]
        ancienne = self.hub.session_de(compte.id)
        if ancienne and ancienne is not self:
            ancienne.pousser(["BYE|LOGGED IN ELSEWHERE"])
            self.hub.oublier(ancienne)
            ancienne.fermer(rst=True, cause="connecte ailleurs")
        self.compte = compte
        self.hub.base.noter_connexion(compte.id)
        log.info("login %s %s %s", self.ip, compte.nick, self.version_journal())
        return [f"OK|{compte.nick}|{self.hub.base.non_lus(compte.id)}"] + self.hub.avis_version(self.version)

    # --- forums ------------------------------------------------------------
    async def c_forums(self, args):
        lignes = [f"F|{f['id']}|{f['n']}|{dbm.date(f['last']) if f['last'] else '-'}|{f['name']}"
                  for f in self.hub.base.forums()]
        return lignes + ["END"]

    @staticmethod
    def ligne_sujet(t) -> str:
        return f"T|{t['id']}|{t['replies']}|{t['nick']}|{dbm.date(t['last_post'])}|{t['title']}"

    async def c_topics(self, args):
        fid, page = entier(args[0]), max(1, entier(args[1]) if len(args) > 1 else 1)
        if not self.hub.base.forum_existe(fid):
            return erreur("NOTFOUND", "no such forum")
        rows, n = self.hub.base.sujets(fid, page, PAR_PAGE_SUJETS)
        return [self.ligne_sujet(t) for t in rows] + [f"END|{page}|{n}"]

    async def c_read(self, args):
        tid, page = entier(args[0]), entier(args[1]) if len(args) > 1 else 1
        t = self.hub.base.sujet(tid)
        if not t:
            return erreur("NOTFOUND", "no such topic")
        if page <= 0:                       # 0 = dernière page (après une réponse)
            page = dbm.pages(t["replies"] + 1, PAR_PAGE_MESSAGES)
        rows, n = self.hub.base.messages(tid, page, PAR_PAGE_MESSAGES)
        lignes = [self.ligne_sujet(t)]
        for p in rows:
            lignes.append(f"P|{p['id']}|{p['nick']}|{dbm.date(p['created'])}")
            lignes += [f"B|{l}" for l in p["body"].split("\n")]
        return lignes + [f"END|{page}|{n}"]

    def titre(self, brut: str) -> str:
        t = self.hub.texte(brut).strip()
        if not 1 <= len(t) <= TITRE_MAX:
            raise ValueError
        return t

    async def c_post(self, args):
        try:
            fid, titre = entier(args[0]), self.titre(args[1])
        except (ValueError, IndexError):
            return self.attendre_texte(refus=erreur("PARAM", "bad parameters"))
        if not self.hub.base.forum_existe(fid):
            return self.attendre_texte(refus=erreur("NOTFOUND", "no such forum"))
        uid, nick = self.compte.id, self.compte.nick

        def enregistrer(corps):
            tid = self.hub.base.nouveau_sujet(fid, uid, titre, corps)
            log.info("sujet %d par %s (forum %d)", tid, nick, fid)
            return [f"OK|{tid}"]
        return self.attendre_texte(enregistrer)

    async def c_reply(self, args):
        try:
            tid = entier(args[0])
        except (ValueError, IndexError):
            return self.attendre_texte(refus=erreur("PARAM", "bad parameters"))
        if not self.hub.base.sujet(tid):
            return self.attendre_texte(refus=erreur("NOTFOUND", "no such topic"))
        uid, nick = self.compte.id, self.compte.nick

        def enregistrer(corps):
            pid = self.hub.base.repondre(tid, uid, corps)
            log.info("reponse %d par %s (sujet %d)", pid, nick, tid)
            return [f"OK|{pid}"]
        return self.attendre_texte(enregistrer)

    # --- courrier ----------------------------------------------------------
    @staticmethod
    def ligne_courrier(m) -> str:
        return f"M|{m['id']}|{m['read']}|{m['nick']}|{dbm.date(m['created'])}|{m['subject']}"

    async def c_mail(self, args):
        page = max(1, entier(args[0]) if args else 1)
        rows, n = self.hub.base.courriers(self.compte.id, page, PAR_PAGE_COURRIER)
        return [self.ligne_courrier(m) for m in rows] + [f"END|{page}|{n}"]

    async def c_mread(self, args):
        m = self.hub.base.courrier(self.compte.id, entier(args[0]))
        if not m:
            return erreur("NOTFOUND", "no such mail")
        return [self.ligne_courrier(m)] + [f"B|{l}" for l in m["body"].split("\n")] + ["END"]

    async def c_send(self, args):
        try:
            dest, objet = self.hub.base.compte(args[0]), self.titre(args[1])
        except (ValueError, IndexError):
            return self.attendre_texte(refus=erreur("PARAM", "bad parameters"))
        if not dest:
            return self.attendre_texte(refus=erreur("NOTFOUND", "no such user"))
        de = self.compte

        def fin(corps):
            self.hub.base.envoyer(de.id, dest.id, objet, corps)
            s = self.hub.session_de(dest.id)
            if s:
                s.pousser([f"NOTE|NEW MAIL FROM {de.nick}"])
            return ["OK"]
        return self.attendre_texte(fin)

    async def c_mdel(self, args):
        if not self.hub.base.effacer_courrier(self.compte.id, entier(args[0])):
            return erreur("NOTFOUND", "no such mail")
        return ["OK"]

    # --- chat --------------------------------------------------------------
    async def c_rooms(self, args):
        return [f"R|{s}|{len(self.hub.salles[s])}" for s in SALLES] + ["END"]

    async def c_join(self, args):
        salle = args[0].lower()
        if salle not in self.hub.salles:
            return erreur("NOTFOUND", "no such room")
        self.hub.quitter_salle(self)
        self.hub.diffuser(salle, f"CHAT|*|{self.compte.nick} joined")
        self.salle = salle
        self.hub.salles[salle].add(self)
        return [f"C|{l}" for l in self.hub.histo[salle]] + ["END"]

    async def c_say(self, args):
        if not self.salle:
            return erreur("STATE", "join a room first")
        texte = self.hub.texte("|".join(args)).strip()[:CHAT_MAX]
        if not texte:
            return erreur("PARAM", "empty")
        if not self.chat.prendre():
            return erreur("LIMIT", "slow down")
        ligne = f"{self.compte.nick}|{texte}"
        self.hub.diffuser(self.salle, f"CHAT|{ligne}", histo=ligne)
        return ["OK"]

    async def c_leave(self, args):
        self.hub.quitter_salle(self)
        return ["OK"]

    # --- qui est là, fichiers ----------------------------------------------
    async def c_who(self, args):
        return [f"U|{s.compte.nick}|{'chat:' + s.salle if s.salle else 'menu'}"
                for s in self.hub.en_ligne()] + ["END"]

    def fichiers(self) -> list[tuple[str, str, int]]:
        liste = []
        for ligne in lire_liste(self.hub.chemin("files/index.txt")):
            nom, _, desc = ligne.partition("|")
            nom = nom.strip()
            chemin = self.hub.chemin(os.path.join("files", nom))
            if NOM_FICHIER.fullmatch(nom) and os.path.isfile(chemin) and os.path.getsize(chemin) <= TAILLE_FICHIER_MAX:
                liste.append((nom, nettoyer(desc.strip())[:30], os.path.getsize(chemin)))
        return liste

    async def c_files(self, args):
        page = max(1, entier(args[0]) if args else 1)
        liste = self.fichiers()
        debut = (page - 1) * PAR_PAGE_FICHIERS
        lignes = [f"D|{i + 1}|{taille}|{nom}|{desc}"
                  for i, (nom, desc, taille) in enumerate(liste) if debut <= i < debut + PAR_PAGE_FICHIERS]
        return lignes + [f"END|{page}|{dbm.pages(len(liste), PAR_PAGE_FICHIERS)}"]

    async def c_get(self, args):
        i = entier(args[0]) - 1
        liste = self.fichiers()
        if not 0 <= i < len(liste):
            return erreur("NOTFOUND", "no such file")
        with open(self.hub.chemin(os.path.join("files", liste[i][0])), "rb") as f:
            donnees = f.read()
        lignes = [f"X|{donnees[k:k + OCTETS_PAR_X].hex().upper()}"
                  for k in range(0, len(donnees), OCTETS_PAR_X)]
        return lignes + [f"END|{len(donnees)}|{sum(donnees) % 65536}"]


# commande -> (méthode, compte nécessaire)
COMMANDES = {
    "HELLO": ("c_hello", False), "PING": ("c_ping", False), "QUIT": ("c_quit", False),
    "REGISTER": ("c_register", False), "LOGIN": ("c_login", False),
    "FORUMS": ("c_forums", True), "TOPICS": ("c_topics", True), "READ": ("c_read", True),
    "POST": ("c_post", True), "REPLY": ("c_reply", True),
    "MAIL": ("c_mail", True), "MREAD": ("c_mread", True), "SEND": ("c_send", True), "MDEL": ("c_mdel", True),
    "ROOMS": ("c_rooms", True), "JOIN": ("c_join", True), "SAY": ("c_say", True), "LEAVE": ("c_leave", True),
    "WHO": ("c_who", True), "FILES": ("c_files", True), "GET": ("c_get", True),
}


async def lancer(hote: str, port: int, reglages: Reglages) -> tuple[asyncio.Server, Hub]:
    hub = Hub(reglages)
    serveur = await asyncio.start_server(hub.connexion, hote, port, limit=4096)
    return serveur, hub
