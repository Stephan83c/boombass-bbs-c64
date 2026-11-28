"""c64/tools/tape.py : tests sur le vrai C64U. tape.py TEXTE... : tape du texte sur le C64U (minuscules par défaut, \\r = RETURN, {F1} {F7} {STOP} {DEL})."""
import sys, time
sys.path.insert(0, "/home/mbird/Projet_C64/BaseC64/code-reutilisable/outils-pc")
import ultimate as u
SPE = {"{DOWN}": 0x11, "{UP}": 0x91, "{LEFT}": 0x9D, "{RIGHT}": 0x1D, "{F1}": 0x85, "{F7}": 0x88, "{STOP}": 0x03, "{DEL}": 0x14, "{RET}": 0x0D}
def codes(t):
    i = 0
    while i < len(t):
        for k, v in SPE.items():
            if t.startswith(k, i):
                yield v; i += len(k); break
        else:
            c = t[i]; i += 1
            if c.isalpha(): yield ord(c.upper()) | (0x80 if c.isupper() else 0)
            else: yield ord(c)
def essai(f, *a):
    for _ in range(5):          # l'API REST de l'Ultimate rate parfois une requête
        try:
            return f(*a)
        except OSError:
            time.sleep(1)
    raise SystemExit("Ultimate injoignable")
for c in codes(" ".join(sys.argv[1:])):
    while essai(u.lire, 0xC6, 1)[0] != 0: time.sleep(0.05)
    essai(u.ecrire, 0x0277, bytes([c])); essai(u.ecrire, 0xC6, b"\x01")
    time.sleep(0.08)
