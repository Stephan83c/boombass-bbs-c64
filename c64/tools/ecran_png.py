#!/usr/bin/env python3
"""Capture de l'écran du client BBS sur le C64U, en PNG : écran $C000, jeu de caractères en RAM $C800 et couleurs
$D800 relus par l'API REST (image exacte, sans carte de capture).

    python3 tools/ecran_png.py sortie.png        (ULTIMATE=192.168.1.27 par défaut)
"""
import os
import sys
import time
import urllib.request

from PIL import Image

HOTE = os.environ.get("ULTIMATE", "192.168.1.27")
PAL = [(0, 0, 0), (255, 255, 255), (136, 57, 50), (103, 182, 189), (139, 63, 150), (85, 160, 73), (64, 49, 141),
       (191, 206, 114), (139, 84, 41), (87, 66, 0), (184, 105, 98), (80, 80, 80), (120, 120, 120), (148, 224, 137),
       (120, 105, 196), (159, 159, 159)]


def mem(adresse, n):
    for _ in range(5):
        try:
            url = "http://%s/v1/machine:readmem?address=%04X&length=%d" % (HOTE, adresse, n)
            return urllib.request.urlopen(url, timeout=10).read()
        except OSError:
            time.sleep(1)
    raise SystemExit("Ultimate injoignable")


def main():
    # adresses relues dans le VIC (ce qu'il affiche vraiment), pas supposées
    d018, dd00 = mem(0xD018, 1)[0], mem(0xDD00, 1)[0]
    banque = (3 - (dd00 & 3)) * 0x4000
    ecran, police = banque + (d018 >> 4) * 0x400, banque + ((d018 >> 1) & 7) * 0x800
    if police in (0x1000, 0x1800, 0x9000, 0x9800):
        raise SystemExit("le VIC lit la ROM de caractères (%04X) : non reconstituable ici" % police)
    print("écran %04X, caractères %04X" % (ecran, police))
    scr, font, col, vic = mem(ecran, 1000), mem(police, 2048), mem(0xD800, 1000), mem(0xD020, 2)
    im = Image.new("RGB", (384, 272), PAL[vic[0] & 15])
    px = im.load()
    for i in range(1000):
        cx, cy, c = i % 40, i // 40, scr[i]
        for r in range(8):
            b = font[c * 8 + r]
            for k in range(8):
                on = (b >> (7 - k)) & 1
                px[32 + cx * 8 + k, 36 + cy * 8 + r] = PAL[col[i] & 15] if on else PAL[vic[1] & 15]
    im.resize((768, 544), Image.NEAREST).save(sys.argv[1])


if __name__ == "__main__":
    main()
