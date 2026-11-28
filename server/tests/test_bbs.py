"""Tests de bout en bout du serveur, par de vraies connexions TCP."""

from __future__ import annotations

import asyncio

import pytest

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
async def bbs(tmp_path):
    (tmp_path / "files").mkdir()
    (tmp_path / "files" / "demo.prg").write_bytes(bytes(range(200)))
    (tmp_path / "files" / "index.txt").write_text("demo.prg|A demo\nabsent.prg|missing\n")
    (tmp_path / "banned_words.txt").write_text("zut\n")
    serveur, hub = await lancer("127.0.0.1", 0, Reglages(db=str(tmp_path / "t.db"), dossier=str(tmp_path)))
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
    assert (await d.cmd("REGISTER|alice|other"))[0].startswith("ERR|TAKEN")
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
    assert (await a.cmd("FILES|1")) == ["D|1|200|demo.prg|A demo", "END|1|1"]
    r = await a.cmd("GET|1")
    donnees = b"".join(bytes.fromhex(l[2:]) for l in r[:-1])
    assert donnees == bytes(range(200)) and len(r) == 5
    assert r[-1] == f"END|200|{sum(range(200))}"
    assert (await a.cmd("GET|2"))[0].startswith("ERR|NOTFOUND")
