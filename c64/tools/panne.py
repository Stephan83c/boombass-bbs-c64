#!/usr/bin/env python3
"""Proxy de pannes entre le client BBS du C64 et le serveur (étape 5 de SPEC.md).

    panne.py --ecoute 6464 --serveur 127.0.0.1:6465 --ctrl FICHIER

FICHIER contient une file de pannes, une par ligne : la première est lue à chaque connexion et à chaque ligne du C64, et
retirée dès qu'elle a eu lieu (« pass » quand la file est vide). Forme : DÉCLENCHEUR:ACTION
  déclencheurs : accept            dès l'acceptation de la connexion
                 cmd=MOT           quand le C64 envoie une ligne commençant par MOT (la panne remplace la réponse)
                 cmd=MOT+N         idem, mais après N octets de la réponse du serveur
  actions      : fin               fermeture normale (FIN)
                 rst               RST
                 mute              plus rien vers le C64, socket gardé ouvert (on note ce qu'il fait ensuite)
                 slow              réponse au compte-gouttes : 16 octets toutes les 0,3 s (doit réussir)
                 garbage           300 octets sans fin de ligne avant la réponse (le C64 doit s'en remettre)
Exemples : accept:rst   cmd=HELLO:mute   cmd=FORUMS+40:fin   cmd=GET+3000:rst   cmd=FORUMS:slow
"""
import argparse
import socket
import struct
import threading
import time
from pathlib import Path


def log(cid, msg):
    print(f"{time.strftime('%H:%M:%S')} [{cid}] {msg}", flush=True)


def rst(s):
    """RST immédiat. SHUT_RD réveille un fil bloqué dans recv() sur ce socket : sans cela, Linux attend la fin de ce
    recv() pour vraiment fermer, et le RST ne part pas (vu à l'essai 2d)."""
    try:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        s.shutdown(socket.SHUT_RD)
    except OSError:
        pass
    s.close()


class Liaison:
    def __init__(self, cid, c64, ctrl, serveur):
        self.cid, self.c64, self.ctrl, self.serveur = cid, c64, ctrl, serveur
        self.srv = None
        self.armee = None          # (action, seuil d'octets) en attente sur la réponse en cours
        self.muette = False
        self.finie = False
        self.verrou = threading.Lock()

    def mode(self):
        try:
            lignes = [l.strip() for l in self.ctrl.read_text().splitlines() if l.strip()]
            return lignes[0] if lignes else "pass"
        except FileNotFoundError:
            return "pass"

    def consommer(self):
        """retire la panne en tête de la file (FICHIER = une panne par ligne)"""
        lignes = [l.strip() for l in self.ctrl.read_text().splitlines() if l.strip()]
        self.ctrl.write_text("\n".join(lignes[1:] or ["pass"]) + "\n")

    def couper(self, action):
        log(self.cid, f"PANNE : {action}")
        self.consommer()
        if action == "fin":
            self.finie = True
            self.c64.shutdown(socket.SHUT_RDWR)
            self.c64.close()
            self.srv.close()
        elif action == "rst":
            self.finie = True
            rst(self.c64)
            self.srv.close()
        elif action == "mute":
            self.muette = True

    def depuis_c64(self):
        buf = b""
        try:
            while not self.finie:
                d = self.c64.recv(4096)
                if not d:
                    if self.finie:
                        return
                    log(self.cid, "le C64 ferme la connexion")
                    try:
                        self.srv.shutdown(socket.SHUT_WR)   # demi-fermeture : on laisse finir la réponse
                    except OSError:
                        pass
                    return
                buf += d
                while b"\n" in buf:
                    ligne, buf = buf.split(b"\n", 1)
                    texte = ligne.decode("ascii", "replace")
                    if not (texte.startswith("B|") and self.muette is False and len(texte) < 3):
                        log(self.cid, ("(muet) " if self.muette else "") + "C64 > " + texte[:60])
                    m = self.mode()
                    if m.startswith("cmd=") and not self.muette:
                        decl, _, action = m[4:].partition(":")
                        mot, _, n = decl.partition("+")
                        if texte.upper().startswith(mot.upper()):
                            if n:
                                self.armee = (action, int(n))
                            elif action in ("fin", "rst"):
                                self.couper(action)
                                return
                            else:
                                self.armee = (action, 0)
                    if not self.muette:
                        self.srv.sendall(ligne + b"\n")
        except OSError as e:
            log(self.cid, f"côté C64 : {e}")
            self.finie = True
            try:
                self.srv.close()
            except OSError:
                pass

    def depuis_serveur(self):
        envoye = 0                 # octets de la réponse armée déjà relayés
        try:
            while not self.finie:
                d = self.srv.recv(4096)
                if not d:
                    break
                if self.muette:
                    continue
                if self.armee:
                    action, seuil = self.armee
                    if action == "garbage":
                        self.consommer()
                        self.armee = None
                        log(self.cid, "PANNE : garbage (300 octets sans fin de ligne)")
                        self.c64.sendall(b"Z" * 300)
                    elif action == "slow":
                        self.consommer()
                        self.armee = None
                        log(self.cid, f"PANNE : slow ({len(d)} octets)")
                        for k in range(0, len(d), 16):
                            self.c64.sendall(d[k:k + 16])
                            time.sleep(0.3)
                        continue
                    elif envoye + len(d) >= seuil:
                        self.c64.sendall(d[:seuil - envoye])
                        self.armee = None
                        self.couper(action)
                        if action in ("fin", "rst"):
                            return
                        continue
                    else:
                        envoye += len(d)
                self.c64.sendall(d)
        except OSError as e:
            if not self.finie:
                log(self.cid, f"côté serveur : {e}")
        finally:
            if not self.muette and not self.finie:
                self.finie = True
                try:
                    self.c64.close()
                except OSError:
                    pass

    def lancer(self):
        m = self.mode()
        if m.startswith("accept:"):
            self.srv = socket.create_connection(self.serveur)
            self.couper(m.split(":", 1)[1])
            if self.finie:
                return
        self.srv = self.srv or socket.create_connection(self.serveur)
        threading.Thread(target=self.depuis_serveur, daemon=True).start()
        self.depuis_c64()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ecoute", type=int, default=6464)
    ap.add_argument("--serveur", default="127.0.0.1:6465")
    ap.add_argument("--ctrl", required=True)
    a = ap.parse_args()
    hote, port = a.serveur.split(":")
    ctrl = Path(a.ctrl)
    ctrl.write_text("pass\n")
    ls = socket.socket()
    ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ls.bind(("0.0.0.0", a.ecoute))
    ls.listen(8)
    log("-", f"proxy {a.ecoute} -> {a.serveur}")
    n = 0
    while True:
        c, adr = ls.accept()
        n += 1
        log(n, f"connexion de {adr[0]} (mode {ctrl.read_text().strip()})")
        threading.Thread(target=Liaison(n, c, ctrl, (hote, int(port))).lancer, daemon=True).start()


if __name__ == "__main__":
    main()
