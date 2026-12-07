#!/usr/bin/env python3
"""Édition des forums et courrier du BBS en ligne, pour le sysop (par SSH, comme deploy/fichier.sh).

    deploy/forum.py forums                          les forums (id, nombre de sujets)
    deploy/forum.py sujets [FORUM]                  les sujets (tous, ou ceux d'un forum)
    deploy/forum.py lire SUJET                      un sujet et ses messages (avec leurs numéros)
    deploy/forum.py poster FORUM "titre" [FICHIER]  nouveau sujet
    deploy/forum.py repondre SUJET [FICHIER]        réponse à un sujet
    deploy/forum.py modifier MESSAGE [FICHIER]      remplace le texte d'un message
    deploy/forum.py titre SUJET "nouveau titre"     renomme un sujet
    deploy/forum.py deplacer SUJET FORUM            change un sujet de forum
    deploy/forum.py supprimer-message MESSAGE       efface un message (le premier d'un sujet : voir supprimer-sujet)
    deploy/forum.py supprimer-sujet SUJET           efface un sujet et tous ses messages
    deploy/forum.py envoyer PSEUDO "objet" [FICHIER] courrier privé à un membre
    deploy/forum.py courriers [N]                   les N derniers courriers reçus (10), sans les marquer lus

FORUM : numéro ou nom (« Commodore 64 »). Sans FICHIER, le texte s'écrit dans Kate (fermer l'onglet pour envoyer ;
autre éditeur : BBS_EDITEUR=nano, sans Kate : $VISUAL, $EDITOR ou nano) ;
pour modifier, l'éditeur s'ouvre sur le texte actuel ; « - » lit l'entrée standard. Les lignes de commentaire « # »
sont ignorées dans l'éditeur. Options : --auteur PSEUDO (Stephan par défaut), --oui (pas de confirmation).

Le texte passe par le code du serveur (bbs.texte : alphabet du C64, lignes coupées à 38 colonnes, 100 lignes,
titre ou objet de 1 à 30 caractères) : il s'affiche comme un message écrit sur le C64. Le serveur relit la base à chaque
demande : pas de redémarrage. Essai sans le VPS : --base CHEMIN.db --app CHEMIN/server (base locale).
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile

HOTE = os.environ.get("BBS_HOTE", "bbs-vps")
AUTEUR = "Stephan"
LARGEUR, LIGNES_MAX, TITRE_MAX = 38, 100, 30     # comme bbs/server.py


# ---------------------------------------------------------------------------------------------------------------
# Partie exécutée là où est la base (le VPS) : reçoit une demande JSON, rend une réponse JSON.
def distant(demande: dict) -> dict:
    import sqlite3
    import time
    sys.path.insert(0, os.path.expanduser(demande["app"]))
    from bbs.texte import couper, nettoyer

    cx = sqlite3.connect(os.path.expanduser(demande["base"]), isolation_level=None, timeout=10)
    cx.row_factory = sqlite3.Row
    cx.execute("PRAGMA foreign_keys = ON")
    q = lambda sql, *a: cx.execute(sql, a).fetchall()
    un = lambda sql, *a: cx.execute(sql, a).fetchone()
    a = demande["args"]

    def erreur(msg):
        return {"erreur": msg}

    def forum(f):
        r = un("SELECT id, name FROM forums WHERE id = ?", int(f)) if str(f).isdigit() else \
            un("SELECT id, name FROM forums WHERE name = ? COLLATE NOCASE", f)
        if not r:
            raise LookupError(f"forum inconnu : {f}")
        return r

    def titre(t):
        t = nettoyer(t).strip()
        if not 1 <= len(t) <= TITRE_MAX:
            raise ValueError(f"titre de 1 à {TITRE_MAX} caractères (ici {len(t)})")
        return t

    def corps(texte):
        lignes = []
        for l in texte.split("\n"):
            lignes += couper(nettoyer(l.rstrip()), LARGEUR)
        while lignes and not lignes[-1]:
            lignes.pop()
        while lignes and not lignes[0]:
            lignes.pop(0)
        if not lignes:
            raise ValueError("message vide")
        if len(lignes) > LIGNES_MAX:
            raise ValueError(f"{len(lignes)} lignes une fois coupé à {LARGEUR} colonnes ({LIGNES_MAX} au plus)")
        return "\n".join(lignes)

    def auteur():
        return membre(demande["auteur"])

    def membre(nick):
        r = un("SELECT id, nick FROM users WHERE nick = ? COLLATE NOCASE", nick)
        if not r:
            raise LookupError(f"compte inconnu : {nick}")
        return r

    def sujet(tid):
        r = un("SELECT t.id, t.title, t.forum_id, f.name AS forum, u.nick, t.created FROM topics t "
               "JOIN forums f ON f.id = t.forum_id JOIN users u ON u.id = t.author_id WHERE t.id = ?", int(tid))
        if not r:
            raise LookupError(f"sujet inconnu : {tid}")
        return r

    def message(pid):
        r = un("SELECT p.id, p.topic_id, p.body, u.nick, p.created, "
               "(SELECT MIN(id) FROM posts WHERE topic_id = p.topic_id) AS premier "
               "FROM posts p JOIN users u ON u.id = p.author_id WHERE p.id = ?", int(pid))
        if not r:
            raise LookupError(f"message inconnu : {pid}")
        return r

    def recalculer(tid):          # date du dernier message, qui ordonne la liste des sujets
        cx.execute("UPDATE topics SET last_post = (SELECT MAX(created) FROM posts WHERE topic_id = ?) WHERE id = ?",
                   (tid, tid))

    def transaction(f):
        cx.execute("BEGIN IMMEDIATE")
        try:
            r = f()
            cx.execute("COMMIT")
            return r
        except Exception:
            cx.execute("ROLLBACK")
            raise

    d = lambda t: time.strftime("%Y-%m-%d %H:%M", time.gmtime(t))
    cmd = demande["cmd"]
    try:
        if cmd == "forums":
            return {"lignes": [f"{r['id']:3}  {r['name']:16} {r['n']:4} sujet(s)" for r in q(
                "SELECT f.id, f.name, COUNT(t.id) AS n FROM forums f LEFT JOIN topics t ON t.forum_id = f.id "
                "GROUP BY f.id ORDER BY f.pos")]}
        if cmd == "sujets":
            filtre, par = ("WHERE t.forum_id = ?", (forum(a[0])["id"],)) if a else ("", ())
            rows = q("SELECT t.id, f.name AS forum, t.title, u.nick, t.last_post, "
                     "(SELECT COUNT(*) - 1 FROM posts p WHERE p.topic_id = t.id) AS rep FROM topics t "
                     "JOIN forums f ON f.id = t.forum_id JOIN users u ON u.id = t.author_id "
                     f"{filtre} ORDER BY t.last_post DESC, t.id DESC", *par)
            return {"lignes": [f"{r['id']:4}  {r['forum'][:14]:14} {r['title']:30} {r['nick']:8} "
                               f"{r['rep']:3} rép.  {d(r['last_post'])}" for r in rows] or ["aucun sujet"]}
        if cmd == "lire":
            s = sujet(a[0])
            out = [f"Sujet {s['id']} : {s['title']}  ({s['forum']}, par {s['nick']})"]
            for p in q("SELECT p.id, p.body, p.created, u.nick FROM posts p JOIN users u ON u.id = p.author_id "
                       "WHERE p.topic_id = ? ORDER BY p.id", s["id"]):
                out += ["", f"--- message {p['id']} : {p['nick']}, {d(p['created'])} " + "-" * 10]
                out += p["body"].split("\n")
            return {"lignes": out}
        if cmd == "texte":                 # texte actuel d'un message, pour l'éditeur
            return {"texte": message(a[0])["body"]}
        if cmd == "poster":
            f, t, c, u = forum(a[0]), titre(a[1]), corps(a[2]), auteur()
            now = int(time.time())

            def faire():
                tid = cx.execute("INSERT INTO topics(forum_id, title, author_id, created, last_post) "
                                 "VALUES (?, ?, ?, ?, ?)", (f["id"], t, u["id"], now, now)).lastrowid
                cx.execute("INSERT INTO posts(topic_id, author_id, created, body) VALUES (?, ?, ?, ?)",
                           (tid, u["id"], now, c))
                return tid
            tid = transaction(faire)
            return {"lignes": [f"sujet {tid} créé dans {f['name']} : « {t} », par {u['nick']}"], "sujet": tid}
        if cmd == "repondre":
            s, c, u = sujet(a[0]), corps(a[1]), auteur()
            now = int(time.time())

            def faire():
                pid = cx.execute("INSERT INTO posts(topic_id, author_id, created, body) VALUES (?, ?, ?, ?)",
                                 (s["id"], u["id"], now, c)).lastrowid
                recalculer(s["id"])
                return pid
            pid = transaction(faire)
            return {"lignes": [f"message {pid} ajouté au sujet {s['id']}, par {u['nick']}"], "sujet": s["id"]}
        if cmd == "modifier":
            m, c = message(a[0]), corps(a[1])
            transaction(lambda: cx.execute("UPDATE posts SET body = ? WHERE id = ?", (c, m["id"])))
            return {"lignes": [f"message {m['id']} modifié (sujet {m['topic_id']}, date inchangée)"],
                    "sujet": m["topic_id"]}
        if cmd == "titre":
            s, t = sujet(a[0]), titre(a[1])
            transaction(lambda: cx.execute("UPDATE topics SET title = ? WHERE id = ?", (t, s["id"])))
            return {"lignes": [f"sujet {s['id']} : « {s['title']} » -> « {t} »"]}
        if cmd == "deplacer":
            s, f = sujet(a[0]), forum(a[1])
            transaction(lambda: cx.execute("UPDATE topics SET forum_id = ? WHERE id = ?", (f["id"], s["id"])))
            return {"lignes": [f"sujet {s['id']} : {s['forum']} -> {f['name']}"]}
        if cmd == "decrire-message":
            m = message(a[0])
            return {"lignes": [f"message {m['id']} de {m['nick']}, sujet {m['topic_id']} :"]
                    + m["body"].split("\n")[:6], "premier": m["id"] == m["premier"]}
        if cmd == "decrire-sujet":
            s = sujet(a[0])
            n = un("SELECT COUNT(*) FROM posts WHERE topic_id = ?", s["id"])[0]
            return {"lignes": [f"sujet {s['id']} « {s['title']} » ({s['forum']}, par {s['nick']}), {n} message(s)"]}
        if cmd == "supprimer-message":
            m = message(a[0])
            if m["id"] == m["premier"]:
                raise ValueError("c'est le premier message du sujet : supprimer-sujet efface le sujet entier")

            def faire():
                cx.execute("DELETE FROM posts WHERE id = ?", (m["id"],))
                recalculer(m["topic_id"])
            transaction(faire)
            return {"lignes": [f"message {m['id']} effacé (sujet {m['topic_id']})"]}
        if cmd == "supprimer-sujet":
            s = sujet(a[0])

            def faire():
                n = cx.execute("DELETE FROM posts WHERE topic_id = ?", (s["id"],)).rowcount
                cx.execute("DELETE FROM topics WHERE id = ?", (s["id"],))
                return n
            n = transaction(faire)
            return {"lignes": [f"sujet {s['id']} « {s['title']} » effacé, avec {n} message(s)"]}
        if cmd == "envoyer":
            dest, t, c, u = membre(a[0]), titre(a[1]), corps(a[2]), auteur()
            mid = transaction(lambda: cx.execute(
                "INSERT INTO mail(to_id, from_id, subject, created, body) VALUES (?, ?, ?, ?, ?)",
                (dest["id"], u["id"], t, int(time.time()), c)).lastrowid)
            return {"lignes": [f"courrier {mid} envoyé à {dest['nick']} par {u['nick']} : « {t} »", ""]
                    + c.split("\n")}
        if cmd == "courriers":
            u = auteur()
            out = []
            for m in q("SELECT m.id, m.read, m.created, m.subject, m.body, f.nick FROM mail m "
                       "JOIN users f ON f.id = m.from_id WHERE m.to_id = ? ORDER BY m.id DESC LIMIT ?",
                       u["id"], int(a[0]) if a else 10):
                out += ([""] if out else []) + [f"--- courrier {m['id']} de {m['nick']}, {d(m['created'])}"
                                                f"{'' if m['read'] else ' (non lu)'} : {m['subject']} " + "-" * 6]
                out += m["body"].split("\n")
            return {"lignes": out or [f"aucun courrier pour {u['nick']}"]}
        return erreur(f"commande inconnue : {cmd}")
    except (LookupError, ValueError) as e:
        return erreur(str(e))


# ---------------------------------------------------------------------------------------------------------------
# Partie locale : prépare la demande, l'envoie (SSH, ou en direct avec --base), affiche la réponse.
def appeler(opts, cmd: str, *args) -> dict:
    demande = {"cmd": cmd, "args": list(args), "auteur": opts.auteur,
               "base": opts.base or "~/bbs/data/db/bbs.db", "app": opts.app or "~/bbs/app/server"}
    if opts.base:                                   # essai local, sans SSH
        return distant(demande)
    charge = base64.b64encode(json.dumps(demande).encode()).decode()
    code = open(os.path.abspath(__file__), encoding="utf-8").read()
    r = subprocess.run(["ssh", HOTE, f"python3 - {charge}"], input=code, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"échec SSH ({HOTE}) :\n{r.stderr.strip()}")
    return json.loads(r.stdout.strip().splitlines()[-1])


def editer(initial: str, entete: str) -> str:
    import shutil       # Kate par défaut (-b : attendre la fermeture de l'onglet) ; BBS_EDITEUR pour en changer
    ed = os.environ.get("BBS_EDITEUR") or ("kate -b" if shutil.which("kate") else None) \
        or os.environ.get("VISUAL") or os.environ.get("EDITOR") or "nano"
    with tempfile.NamedTemporaryFile("w+", suffix=".txt", delete=False, encoding="utf-8") as f:
        f.write("\n".join("# " + l for l in entete.split("\n")) + "\n" + initial + ("\n" if initial else ""))
        chemin = f.name
    try:
        subprocess.run(ed.split() + [chemin], check=True)
        texte = open(chemin, encoding="utf-8").read()
    finally:
        os.unlink(chemin)
    return "\n".join(l for l in texte.split("\n") if not l.startswith("#"))


def lire_texte(fichier: str | None, initial: str, entete: str) -> str:
    if fichier == "-":
        return sys.stdin.read()
    if fichier:
        return open(fichier, encoding="utf-8").read()
    return editer(initial, entete)


AIDE_EDITEUR = ("Texte du message (lignes de « # » ignorées). Alphabet du C64 : les accents sont retirés.\n"
                f"Lignes coupées à {LARGEUR} colonnes, {LIGNES_MAX} lignes au plus. Fichier vide : rien n'est fait.\n"
                + "-" * LARGEUR + "| <- colonne 38")


def main() -> None:
    p = argparse.ArgumentParser(description="Édition des forums et courrier du BBS en ligne (sysop).",
                                formatter_class=argparse.RawDescriptionHelpFormatter, epilog=__doc__.split("\n\n")[1])
    p.add_argument("cmd")
    p.add_argument("args", nargs="*")
    p.add_argument("--auteur", default=AUTEUR, help=f"pseudo de l'auteur (défaut : {AUTEUR})")
    p.add_argument("--oui", action="store_true", help="ne pas demander de confirmation")
    p.add_argument("--base", help=argparse.SUPPRESS)
    p.add_argument("--app", help=argparse.SUPPRESS)
    o = p.parse_args()
    a, cmd = o.args, o.cmd
    besoin = {"forums": (0, 0), "sujets": (0, 1), "lire": (1, 1), "poster": (2, 3), "repondre": (1, 2),
              "modifier": (1, 2), "titre": (2, 2), "deplacer": (2, 2), "supprimer-message": (1, 1),
              "supprimer-sujet": (1, 1), "envoyer": (2, 3), "courriers": (0, 1)}
    if cmd not in besoin:
        p.print_help()
        sys.exit(2)
    if not besoin[cmd][0] <= len(a) <= besoin[cmd][1]:
        sys.exit(f"{cmd} : mauvais nombre d'arguments (voir --help)")

    if cmd == "courriers" and a and not a[0].isdigit():
        sys.exit("courriers : N est un nombre")
    if cmd in ("poster", "repondre", "modifier", "envoyer"):
        a2 = cmd in ("poster", "envoyer")               # deux arguments avant le FICHIER
        fichier = a[2] if a2 and len(a) > 2 else a[1] if not a2 and len(a) > 1 else None
        initial = ""
        if cmd == "modifier":
            r = appeler(o, "texte", a[0])
            if "erreur" in r:
                sys.exit(r["erreur"])
            initial = r["texte"]
        texte = lire_texte(fichier, initial, AIDE_EDITEUR)
        if not texte.strip():
            sys.exit("texte vide : rien n'est fait")
        if cmd == "modifier" and texte.strip() == initial.strip():
            sys.exit("texte inchangé : rien n'est fait")
        a = (a[:2] if a2 else a[:1]) + [texte]
    elif cmd.startswith("supprimer") and not o.oui:
        r = appeler(o, "decrire-" + cmd.split("-")[1], a[0])
        if "erreur" in r:
            sys.exit(r["erreur"])
        print("\n".join(r["lignes"]))
        if input("Effacer définitivement ? (o/N) ").strip().lower() not in ("o", "oui", "y", "yes"):
            sys.exit("rien n'est fait")

    r = appeler(o, cmd, *a)
    if "erreur" in r:
        sys.exit(r["erreur"])
    print("\n".join(r["lignes"]))
    if "sujet" in r:                                # montrer le résultat tel qu'il sera lu sur le C64
        print()
        print("\n".join(appeler(o, "lire", str(r["sujet"]))["lignes"]))


if __name__ == "__main__":
    if len(sys.argv) == 2 and not sys.argv[1].startswith("-") and sys.argv[0] == "-":
        print(json.dumps(distant(json.loads(base64.b64decode(sys.argv[1])))))   # côté VPS (python3 - CHARGE)
    else:
        main()
