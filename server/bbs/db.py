"""Base SQLite du BBS : comptes, forums, sujets, messages, courrier.

Les textes sont stockés déjà nettoyés (alphabet du C64), lignes séparées par LF.
Toutes les requêtes sont paramétrées.
"""

from __future__ import annotations

import hashlib
import hmac
import os
import sqlite3
import time
from dataclasses import dataclass

FORUMS_DEPART = ["General", "Commodore 64", "SID music", "Demo scene", "Help"]

SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY,
    nick TEXT NOT NULL UNIQUE COLLATE NOCASE,
    salt BLOB NOT NULL,
    pwhash BLOB NOT NULL,
    created INTEGER NOT NULL,
    last_login INTEGER,
    sysop INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS forums (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    pos INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS topics (
    id INTEGER PRIMARY KEY,
    forum_id INTEGER NOT NULL REFERENCES forums(id),
    title TEXT NOT NULL,
    author_id INTEGER NOT NULL REFERENCES users(id),
    created INTEGER NOT NULL,
    last_post INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS topics_forum ON topics(forum_id, last_post);
CREATE TABLE IF NOT EXISTS posts (
    id INTEGER PRIMARY KEY,
    topic_id INTEGER NOT NULL REFERENCES topics(id),
    author_id INTEGER NOT NULL REFERENCES users(id),
    created INTEGER NOT NULL,
    body TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS posts_topic ON posts(topic_id, id);
CREATE TABLE IF NOT EXISTS mail (
    id INTEGER PRIMARY KEY,
    to_id INTEGER NOT NULL REFERENCES users(id),
    from_id INTEGER NOT NULL REFERENCES users(id),
    subject TEXT NOT NULL,
    created INTEGER NOT NULL,
    body TEXT NOT NULL,
    read INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS mail_to ON mail(to_id, id);
"""

# scrypt : ~16 Mo et quelques dizaines de ms par calcul
SCRYPT = dict(n=2 ** 14, r=8, p=1, dklen=32)


def hacher(mdp: str, sel: bytes) -> bytes:
    return hashlib.scrypt(mdp.encode("ascii"), salt=sel, **SCRYPT)


def date(t: int) -> str:
    return time.strftime("%Y-%m-%d %H:%M", time.gmtime(t))


def pages(total: int, par_page: int) -> int:
    return max(1, (total + par_page - 1) // par_page)


@dataclass
class Compte:
    id: int
    nick: str
    sysop: bool


class Base:
    def __init__(self, chemin: str):
        self.cx = sqlite3.connect(chemin, isolation_level=None)
        self.cx.row_factory = sqlite3.Row
        self.cx.execute("PRAGMA foreign_keys = ON")
        self.cx.executescript(SCHEMA)
        if not self.cx.execute("SELECT 1 FROM forums").fetchone():
            for pos, nom in enumerate(FORUMS_DEPART):
                self.cx.execute("INSERT INTO forums(name, pos) VALUES (?, ?)", (nom, pos))

    def fermer(self) -> None:
        self.cx.close()

    # --- comptes -----------------------------------------------------------
    def compte(self, nick: str) -> Compte | None:
        r = self.cx.execute("SELECT id, nick, sysop FROM users WHERE nick = ?", (nick,)).fetchone()
        return Compte(r["id"], r["nick"], bool(r["sysop"])) if r else None

    def creer_compte(self, nick: str, sel: bytes, h: bytes) -> Compte | None:
        """None si le pseudo est déjà pris."""
        try:
            cur = self.cx.execute(
                "INSERT INTO users(nick, salt, pwhash, created, last_login) VALUES (?, ?, ?, ?, ?)",
                (nick, sel, h, int(time.time()), int(time.time())))
        except sqlite3.IntegrityError:
            return None
        return Compte(cur.lastrowid, nick, False)

    def secret(self, nick: str) -> tuple[Compte, bytes, bytes] | None:
        r = self.cx.execute("SELECT id, nick, sysop, salt, pwhash FROM users WHERE nick = ?",
                            (nick,)).fetchone()
        if not r:
            return None
        return Compte(r["id"], r["nick"], bool(r["sysop"])), r["salt"], r["pwhash"]

    def noter_connexion(self, uid: int) -> None:
        self.cx.execute("UPDATE users SET last_login = ? WHERE id = ?", (int(time.time()), uid))

    # --- forums ------------------------------------------------------------
    def forums(self) -> list[sqlite3.Row]:
        return self.cx.execute(
            "SELECT f.id, f.name, COUNT(t.id) AS n, MAX(t.last_post) AS last "
            "FROM forums f LEFT JOIN topics t ON t.forum_id = f.id "
            "GROUP BY f.id ORDER BY f.pos").fetchall()

    def forum_existe(self, fid: int) -> bool:
        return self.cx.execute("SELECT 1 FROM forums WHERE id = ?", (fid,)).fetchone() is not None

    def sujets(self, fid: int, page: int, par_page: int) -> tuple[list[sqlite3.Row], int]:
        total = self.cx.execute("SELECT COUNT(*) FROM topics WHERE forum_id = ?", (fid,)).fetchone()[0]
        rows = self.cx.execute(
            "SELECT t.id, t.title, t.last_post, u.nick, "
            "(SELECT COUNT(*) - 1 FROM posts p WHERE p.topic_id = t.id) AS replies "
            "FROM topics t JOIN users u ON u.id = t.author_id WHERE t.forum_id = ? "
            "ORDER BY t.last_post DESC, t.id DESC LIMIT ? OFFSET ?",
            (fid, par_page, (page - 1) * par_page)).fetchall()
        return rows, pages(total, par_page)

    def sujet(self, tid: int) -> sqlite3.Row | None:
        return self.cx.execute(
            "SELECT t.id, t.title, t.last_post, u.nick, "
            "(SELECT COUNT(*) - 1 FROM posts p WHERE p.topic_id = t.id) AS replies "
            "FROM topics t JOIN users u ON u.id = t.author_id WHERE t.id = ?", (tid,)).fetchone()

    def messages(self, tid: int, page: int, par_page: int) -> tuple[list[sqlite3.Row], int]:
        total = self.cx.execute("SELECT COUNT(*) FROM posts WHERE topic_id = ?", (tid,)).fetchone()[0]
        rows = self.cx.execute(
            "SELECT p.id, p.created, p.body, u.nick FROM posts p JOIN users u ON u.id = p.author_id "
            "WHERE p.topic_id = ? ORDER BY p.id LIMIT ? OFFSET ?",
            (tid, par_page, (page - 1) * par_page)).fetchall()
        return rows, pages(total, par_page)

    def nouveau_sujet(self, fid: int, uid: int, titre: str, corps: str) -> int:
        t = int(time.time())
        self.cx.execute("BEGIN")
        try:
            tid = self.cx.execute(
                "INSERT INTO topics(forum_id, title, author_id, created, last_post) VALUES (?, ?, ?, ?, ?)",
                (fid, titre, uid, t, t)).lastrowid
            self.cx.execute("INSERT INTO posts(topic_id, author_id, created, body) VALUES (?, ?, ?, ?)",
                            (tid, uid, t, corps))
            self.cx.execute("COMMIT")
        except Exception:
            self.cx.execute("ROLLBACK")
            raise
        return tid

    def repondre(self, tid: int, uid: int, corps: str) -> int:
        t = int(time.time())
        self.cx.execute("BEGIN")
        try:
            pid = self.cx.execute(
                "INSERT INTO posts(topic_id, author_id, created, body) VALUES (?, ?, ?, ?)",
                (tid, uid, t, corps)).lastrowid
            self.cx.execute("UPDATE topics SET last_post = ? WHERE id = ?", (t, tid))
            self.cx.execute("COMMIT")
        except Exception:
            self.cx.execute("ROLLBACK")
            raise
        return pid

    # --- courrier ----------------------------------------------------------
    def non_lus(self, uid: int) -> int:
        return self.cx.execute("SELECT COUNT(*) FROM mail WHERE to_id = ? AND read = 0", (uid,)).fetchone()[0]

    def courriers(self, uid: int, page: int, par_page: int) -> tuple[list[sqlite3.Row], int]:
        total = self.cx.execute("SELECT COUNT(*) FROM mail WHERE to_id = ?", (uid,)).fetchone()[0]
        rows = self.cx.execute(
            "SELECT m.id, m.read, m.created, m.subject, u.nick FROM mail m JOIN users u ON u.id = m.from_id "
            "WHERE m.to_id = ? ORDER BY m.id DESC LIMIT ? OFFSET ?",
            (uid, par_page, (page - 1) * par_page)).fetchall()
        return rows, pages(total, par_page)

    def courrier(self, uid: int, mid: int) -> sqlite3.Row | None:
        r = self.cx.execute(
            "SELECT m.id, m.read, m.created, m.subject, m.body, u.nick FROM mail m "
            "JOIN users u ON u.id = m.from_id WHERE m.id = ? AND m.to_id = ?", (mid, uid)).fetchone()
        if r:
            self.cx.execute("UPDATE mail SET read = 1 WHERE id = ?", (mid,))
        return r

    def envoyer(self, de: int, a: int, objet: str, corps: str) -> int:
        return self.cx.execute(
            "INSERT INTO mail(to_id, from_id, subject, created, body) VALUES (?, ?, ?, ?, ?)",
            (a, de, objet, int(time.time()), corps)).lastrowid

    def effacer_courrier(self, uid: int, mid: int) -> bool:
        return self.cx.execute("DELETE FROM mail WHERE id = ? AND to_id = ?", (mid, uid)).rowcount == 1


def nouveau_sel() -> bytes:
    return os.urandom(16)


def verifier(mdp: str, sel: bytes, h: bytes) -> bool:
    return hmac.compare_digest(hacher(mdp, sel), h)
