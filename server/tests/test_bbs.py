"""Tests de bout en bout du serveur, par de vraies connexions TCP."""

from __future__ import annotations

import asyncio
import socket

import pytest

from bbs import server as srv
from bbs.server import Reglages, lancer
from bbs.texte import censurer, couper, nettoyer

NON_SOLLICITES = ("CHAT|", "NOTE|", "BYE|")
UNE_LIGNE = ("OK", "ERR|", "PONG")


class Client:
    def __init__(self, r, w):
        self.r, self.w = r, w
        self.pousses: list[str] = []

    async def lire(self) -> str:
        return (await asyncio.wait_for(self.r.readline(), 5)).decode().rstrip("\n")

    def envoyer(self, ligne: str) -> None:
        self.w.write((ligne + "\n").encode())

    async def cmd(self, ligne: str) -> list[str]:
        """Envoie une commande et rend sa réponse (une ligne, ou une liste jusqu'à END)."""
        self.envoyer(ligne)
        return await self.reponse()

    async def reponse(self) -> list[str]:
        lignes = []
        while True:
            l = await self.lire()
            if l.startswith(NON_SOLLICITES):
                self.pousses.append(l)
                continue
            lignes.append(l)
            if (len(lignes) == 1 and l.startswith(UNE_LIGNE)) or l.startswith("END"):
                return lignes

    async def texte(self, entete: str, lignes: list[str], fin: str = "END") -> list[str]:
        self.envoyer(entete)
        for l in lignes:
            self.envoyer("B|" + l)
        return await self.cmd(fin)

    async def attendre_pousse(self, debut: str) -> str:
        while True:
            for p in self.pousses:
                if p.startswith(debut):
                    self.pousses.remove(p)
                    return p
            l = await self.lire()
            if l.startswith(NON_SOLLICITES):
                self.pousses.append(l)


@pytest.fixture
def reglages():
    return {"messages_rafale": 100}


@pytest.fixture
async def bbs(tmp_path, reglages):
    (tmp_path / "files").mkdir()
    (tmp_path / "files" / "demo.prg").write_bytes(bytes(range(200)))
    (tmp_path / "files" / "gros.prg").write_bytes(bytes(65000))
    (tmp_path / "files" / "index.txt").write_text("demo.prg|A demo\nabsent.prg|missing\ngros.prg|big\n")
    (tmp_path / "banned_words.txt").write_text("zut\n")
    serveur, hub = await lancer("127.0.0.1", 0, Reglages(db=str(tmp_path / "t.db"), dossier=str(tmp_path),
                                                          **reglages))
    port = serveur.sockets[0].getsockname()[1]
    clients = []

    async def nouveau(nick: str | None = None) -> Client:
        c = Client(*await asyncio.open_connection("127.0.0.1", port))
        clients.append(c)
        if nick:
            r = await c.cmd(f"REGISTER|{nick}|secret")
            if r[0].startswith("ERR|TAKEN"):
                r = await c.cmd(f"LOGIN|{nick}|secret")
            assert r[0].startswith("OK"), r
        return c

    nouveau.hub = hub
    nouveau.port = port
    yield nouveau
    for c in clients:
        c.w.close()
    serveur.close()
    await serveur.wait_closed()
    hub.base.fermer()


# --- texte -----------------------------------------------------------------
def test_nettoyer():
    assert nettoyer("Élève « café » {x|y}_~") == 'Eleve " cafe " (x/y)--'
    assert nettoyer("日本") == "??"


def test_couper():
    assert couper("a" * 10, 4) == ["aaaa", "aaaa", "aa"]
    assert couper("hello big world", 9) == ["hello big", "world"]
    assert couper("", 38) == [""]


def test_censurer():
    assert censurer("Zut alors, zutique", ["zut"]) == "*** alors, zutique"


# --- connexion -------------------------------------------------------------
async def test_hello_register_login(bbs):
    c = await bbs()
    assert (await c.cmd("HELLO|BBSC64|0.1")) == ["OK|boombass.net|1|0"]
    assert (await c.cmd("FORUMS"))[0].startswith("ERR|NOAUTH")
    assert (await c.cmd("REGISTER|ab|secret"))[0].startswith("ERR|PARAM")
    assert (await c.cmd("REGISTER|Alice|secret")) == ["OK|Alice"]
    d = await bbs()
    assert (await d.cmd("REGISTER|alice|others"))[0].startswith("ERR|TAKEN")
    assert (await d.cmd("REGISTER|bob|short"))[0].startswith("ERR|PARAM")       # 6 caractères minimum
    assert (await d.cmd("REGISTER|bob|" + "x" * 17))[0].startswith("ERR|PARAM")
    assert (await d.cmd("LOGIN|alice|wrong"))[0].startswith("ERR|BADLOGIN")
    assert (await d.cmd("LOGIN|nobody|wrong"))[0].startswith("ERR|BADLOGIN")
    assert (await d.cmd("LOGIN|ALICE|secret")) == ["OK|Alice|0"]
    # l'ancienne session est coupée
    assert await c.attendre_pousse("BYE|") == "BYE|LOGGED IN ELSEWHERE"


async def test_divers(bbs):
    c = await bbs()
    assert (await c.cmd("PING")) == ["PONG"]
    assert (await c.cmd("NIMPORTE"))[0].startswith("ERR|UNKNOWN")
    assert (await c.cmd("X" * 200))[0].startswith("ERR|TOOLONG")
    assert (await c.cmd("PING")) == ["PONG"]
    c.envoyer("QUIT")
    assert await c.lire() == "BYE|goodbye"
    assert await c.r.read() == b""


async def test_limite_comptes(bbs):
    c = await bbs()
    for i in range(3):
        assert (await c.cmd(f"REGISTER|user{i}|secret"))[0].startswith("OK")
        c = await bbs()
    assert (await c.cmd("REGISTER|user9|secret"))[0].startswith("ERR|LIMIT")


async def test_limite_echecs(bbs):
    c = await bbs()
    for _ in range(5):
        assert (await c.cmd("LOGIN|bob|bad"))[0].startswith("ERR|BADLOGIN")
    assert (await c.cmd("LOGIN|bob|bad"))[0].startswith("ERR|LIMIT")


# --- forums ----------------------------------------------------------------
async def test_forums(bbs):
    a = await bbs("alice")
    forums = await a.cmd("FORUMS")
    assert forums[0] == "F|1|0|-|General" and forums[-1] == "END" and len(forums) == 6
    assert (await a.texte("POST|1|Hello Zut", ["First line", "", "x" * 50])) == ["OK|1"]
    assert (await a.texte("REPLY|1", ["Reply here"])) == ["OK|2"]
    sujets = await a.cmd("TOPICS|1|1")
    assert sujets[0].startswith("T|1|1|alice|") and sujets[0].endswith("|Hello ***")
    assert sujets[-1] == "END|1|1"
    lu = await a.cmd("READ|1|1")
    assert lu[1].startswith("P|1|alice|")
    assert lu[2:6] == ["B|First line", "B|", "B|" + "x" * 38, "B|" + "x" * 12]
    assert lu[6].startswith("P|2|alice|") and lu[7] == "B|Reply here" and lu[-1] == "END|1|1"
    assert (await a.cmd("READ|99|1"))[0].startswith("ERR|NOTFOUND")
    assert (await a.cmd("TOPICS|abc|1"))[0].startswith("ERR|PARAM")


async def test_pagination(bbs):
    a = await bbs("alice")
    for i in range(12):
        await a.texte(f"POST|2|Topic {i}", ["body"])
    p1, p2 = await a.cmd("TOPICS|2|1"), await a.cmd("TOPICS|2|2")
    assert len(p1) == 10 and p1[0].endswith("|Topic 11") and p1[-1] == "END|1|2"
    assert len(p2) == 4 and p2[-1] == "END|2|2"
    for i in range(6):
        await a.texte("REPLY|1", [f"reply {i}"])
    dernier = await a.cmd("READ|1|0")
    assert dernier[-1] == "END|2|2" and dernier[-2] == "B|reply 5"


async def test_texte_abort_et_trop_long(bbs):
    a = await bbs("alice")
    assert (await a.texte("POST|1|T", ["x"], fin="ABORT")) == ["OK"]
    assert (await a.texte("POST|1|T", ["x"] * 101))[0].startswith("ERR|TOOLONG")
    assert (await a.texte("POST|1|T", ["", ""]))[0].startswith("ERR|PARAM")
    a.envoyer("POST|1|T")
    assert (await a.cmd("FORUMS"))[0].startswith("ERR|STATE")
    assert (await a.cmd("PING")) == ["PONG"]
    assert (await a.cmd("ABORT")) == ["OK"]
    assert (await a.cmd("TOPICS|1|1")) == ["END|1|1"]


# --- courrier --------------------------------------------------------------
async def test_courrier(bbs):
    a, b = await bbs("alice"), await bbs("bob")
    assert (await a.texte("SEND|bob|Hi Bob", ["How are you?"])) == ["OK"]
    assert await b.attendre_pousse("NOTE|") == "NOTE|NEW MAIL FROM alice"
    liste = await b.cmd("MAIL|1")
    assert liste[0].startswith("M|1|0|alice|") and liste[0].endswith("|Hi Bob")
    assert (await b.cmd("MREAD|1"))[1:] == ["B|How are you?", "END"]
    assert (await b.cmd("MAIL|1"))[0].startswith("M|1|1|")
    assert (await a.cmd("MREAD|1"))[0].startswith("ERR|NOTFOUND")   # pas à elle
    assert (await b.cmd("MDEL|1")) == ["OK"]
    assert (await b.cmd("MAIL|1")) == ["END|1|1"]
    assert (await a.texte("SEND|nobody|x", ["x"]))[0].startswith("ERR|NOTFOUND")


# --- chat ------------------------------------------------------------------
async def test_chat(bbs):
    a, b = await bbs("alice"), await bbs("bob")
    assert (await a.cmd("ROOMS"))[:2] == ["R|lobby|0", "R|c64|0"]
    assert (await a.cmd("SAY|hi"))[0].startswith("ERR|STATE")
    assert (await a.cmd("JOIN|lobby")) == ["END"]
    assert (await b.cmd("JOIN|LOBBY")) == ["END"]
    assert await a.attendre_pousse("CHAT|") == "CHAT|*|bob joined"
    assert (await b.cmd("SAY|Hello | world")) == ["OK"]
    assert await a.attendre_pousse("CHAT|") == "CHAT|bob|Hello / world"
    assert await b.attendre_pousse("CHAT|") == "CHAT|bob|Hello / world"
    who = await a.cmd("WHO")
    assert sorted(who[:-1]) == ["U|alice|chat:lobby", "U|bob|chat:lobby"]
    assert (await b.cmd("LEAVE")) == ["OK"]
    assert await a.attendre_pousse("CHAT|") == "CHAT|*|bob left"
    c = await bbs("carol")
    assert (await c.cmd("JOIN|lobby")) == ["C|bob|Hello / world", "END"]


async def test_chat_limite(bbs):
    a = await bbs("alice")
    await a.cmd("JOIN|sid")
    reps = [(await a.cmd(f"SAY|m{i}"))[0] for i in range(7)]
    assert reps[:5] == ["OK"] * 5 and reps[-1].startswith("ERR|LIMIT")


# --- fichiers --------------------------------------------------------------
async def test_fichiers(bbs):
    a = await bbs("alice")
    assert (await a.cmd("FILES|1")) == ["D|1|200|demo.prg|A demo", "D|2|65000|gros.prg|big", "END|1|1"]
    r = await a.cmd("GET|1")
    donnees = b"".join(bytes.fromhex(l[2:]) for l in r[:-1])
    assert donnees == bytes(range(200)) and len(r) == 5
    assert r[-1] == f"END|200|{sum(range(200))}"
    assert (await a.cmd("GET|3"))[0].startswith("ERR|NOTFOUND")


# --- robustesse (relecture sécurité du 2026-12-03) ---------------------------
async def test_parametres_enormes(bbs):
    a = await bbs("alice")
    for cmd in ("TOPICS|1|99999999999999999999", "READ|99999999999999999999|1", "MDEL|-99999999999999999999"):
        assert (await a.cmd(cmd))[0].startswith("ERR|PARAM")
    assert (await a.cmd("PING")) == ["PONG"]


async def test_refus_apres_end(bbs):
    """Un texte refusé (forum, sujet ou destinataire inconnu, titre vide) ne répond qu'après END."""
    a = await bbs("alice")
    for entete in ("POST|99|T", "POST|99999999999999999999|T", "POST|1|", "REPLY|99", "SEND|nobody|x"):
        assert (await a.texte(entete, ["x", "y"]))[0].startswith("ERR|"), entete
        assert (await a.cmd("PING")) == ["PONG"], entete       # pas de décalage


async def test_texte_sans_fin(bbs):
    a = await bbs("alice")
    a.envoyer("POST|1|T")
    for _ in range(20):
        a.w.write(("B|" + "y" * 150 + "\n").encode() * 100)
        await a.w.drain()
    assert (await a.cmd("PING")) == ["PONG"]
    s = next(x for x in bbs.hub.sessions if x.compte and x.compte.nick == "alice")
    assert len(s.texte_en_cours["lignes"]) <= srv.LIGNES_MAX + srv.LARGEUR
    assert (await a.cmd("END"))[0].startswith("ERR|TOOLONG")


@pytest.mark.parametrize("reglages", [{"messages_rafale": 3}])
async def test_limite_messages(bbs):
    a = await bbs("alice")
    reps = [(await a.texte("POST|1|T", ["x"]))[0] for _ in range(3)]
    reps.append((await a.texte("SEND|alice|T", ["x"]))[0])
    assert reps[:3] == ["OK|1", "OK|2", "OK|3"] and reps[3].startswith("ERR|LIMIT")
    b = await bbs("alice")                         # se reconnecter ne remet pas le compteur à zéro
    assert (await b.texte("REPLY|1", ["x"]))[0].startswith("ERR|LIMIT")


@pytest.mark.parametrize("reglages", [{"connexions_ip_min": 3}])
async def test_limite_connexions(bbs):
    for _ in range(3):
        c = await bbs()
        assert (await c.cmd("PING")) == ["PONG"]
    c = await bbs()
    with pytest.raises((ConnectionError, asyncio.IncompleteReadError, AssertionError)):
        r = await c.cmd("PING")
        assert r == ["PONG"]


async def test_client_qui_ne_lit_plus(bbs, monkeypatch):
    """Un client qui ne lit plus est coupé et ne compte plus dans les limites."""
    monkeypatch.setattr(srv, "DELAI_ENVOI", 1.0)
    await bbs("zombie")                            # crée le compte
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1024)
    s.connect(("127.0.0.1", bbs.port))
    s.sendall(b"LOGIN|zombie|secret\n" + b"GET|2\n" * 40)
    try:
        for _ in range(50):
            await asyncio.sleep(0.1)
            if not any(x.compte and x.compte.nick == "zombie" for x in bbs.hub.sessions):
                break
        assert not any(x.compte and x.compte.nick == "zombie" for x in bbs.hub.sessions)
    finally:
        s.close()


async def test_avis_version(bbs, tmp_path):
    def connecte(c):
        return c.cmd("LOGIN|alice|secret")
    a = await bbs("alice")                            # pas de version.txt : rien
    assert not a.pousses
    (tmp_path / "version.txt").write_text("1.10\n")
    for version, avis in (("1.0", True), ("1.9", True), ("1.10", False), ("2.0", False), ("0.1-DEV", False),
                          ("", False)):
        c = await bbs()
        await c.cmd(f"HELLO|BBSC64|{version}")
        assert (await connecte(c))[0] == "OK|alice|0"
        assert (await c.cmd("PING")) == ["PONG"]     # la NOTE arrive juste après le OK
        assert c.pousses == (["NOTE|New client v1.10: see GitHub releases"] if avis else []), version
    (tmp_path / "version.txt").write_text("1.10\nGet v1.10 in Downloads, R to run it\n")
    c = await bbs()
    await c.cmd("HELLO|BBSC64|1.1")
    assert (await c.cmd("REGISTER|bob|secret")) == ["OK|bob"]
    await c.cmd("PING")
    assert c.pousses == ["NOTE|Get v1.10 in Downloads, R to run it"]
    (tmp_path / "version.txt").write_text("1.2\nNow Mail is faster\n")   # 5e caractère « M » : décalé
    c = await bbs()
    await c.cmd("HELLO|BBSC64|1.1")
    await connecte(c)
    await c.cmd("PING")
    assert c.pousses == ["NOTE| Now Mail is faster"]


async def test_journal_deconnexion(bbs, caplog):
    import logging
    caplog.set_level(logging.INFO, logger="bbs")

    async def ligne_de(nick):
        for _ in range(100):
            for r in caplog.records:
                m = r.getMessage()
                if m.startswith("deconnexion") and f" {nick} " in m:
                    caplog.records.remove(r)
                    return m
            await asyncio.sleep(0.02)
        raise AssertionError(f"pas de deconnexion pour {nick}")

    a = await bbs()
    await a.cmd("HELLO|BBSC64|1.2\x1b[31m")           # caractères de contrôle retirés du journal
    assert (await a.cmd("REGISTER|alice|motdepasse1"))[0] == "OK|alice"
    await a.cmd("PING")
    a.w.close()
    m = await ligne_de("alice")
    assert "v1.231m (fermee par le client ; derniere commande PING il y a" in m
    assert "motdepasse1" not in caplog.text

    b = await bbs()
    await b.cmd("HELLO|BBSC64|1.1")
    await b.cmd("LOGIN|alice|motdepasse1")
    c = await bbs()
    await c.cmd("LOGIN|alice|motdepasse1")
    assert "(connecte ailleurs ; derniere commande LOGIN" in await ligne_de("alice")
    c.envoyer("QUIT")
    assert "v? (QUIT ;" in await ligne_de("alice")
    assert "motdepasse1" not in caplog.text


async def test_journal_login_et_messages(bbs, caplog):
    import logging
    caplog.set_level(logging.INFO, logger="bbs")
    a = await bbs()
    await a.cmd("HELLO|BBSC64|1.2")
    await a.cmd("REGISTER|carol|motdepasse2")
    a2 = await bbs()
    await a2.cmd("HELLO|BBSC64|1.1")
    await a2.cmd("LOGIN|carol|motdepasse2")
    fid = int((await a2.cmd("FORUMS"))[0].split("|")[1])
    tid = int((await a2.texte(f"POST|{fid}|Titre secret", ["corps secret"]))[0].split("|")[1])
    pid = int((await a2.texte(f"REPLY|{tid}", ["reponse secrete"]))[0].split("|")[1])
    msgs = [r.getMessage() for r in caplog.records]
    assert "nouveau compte carol (127.0.0.1) v1.2" in msgs
    assert "login 127.0.0.1 carol v1.1" in msgs
    assert f"sujet {tid} par carol (forum {fid})" in msgs
    assert f"reponse {pid} par carol (sujet {tid})" in msgs
    for secret in ("motdepasse2", "secret", "secrete"):
        assert secret not in caplog.text
