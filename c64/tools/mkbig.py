#!/usr/bin/env python3
"""Génère src/big.inc (données) et src/big_size.inc (dimensions, importé en tête) : le titre géant « boombass.net » dans le style du logo du SID Jukebox (police du C64 agrandie,
chaque point devenant un bloc de 2 x 3 pixels : lettre de 16 x 24 pixels = 2 colonnes x 3 lignes), ici avec le jeu
MINUSCULE de la ROM. Les cases sont découpées en caractères 8 x 8 (doublons fusionnés, case vide = espace) et placées
sur des codes écran que le client n'utilise pas ($5B-$7F et $DB-$FF), dans le jeu de caractères recopié en RAM.

    tools/mkbig.py [--texte boombass.net] [--rom ~/.local/share/vice/C64/chargen-901225-01.bin]

big.inc est versionné : l'assemblage n'a besoin ni de cet outil ni de la ROM (qui n'est pas livrée).
"""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FREE = list(range(0x5B, 0x80)) + list(range(0xDB, 0x100))


def screen_code(ch):
    """code écran du jeu minuscule"""
    if "a" <= ch <= "z":
        return ord(ch) - 96
    if "A" <= ch <= "Z":
        return ord(ch)
    if ch == "@":
        return 0
    return ord(ch)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--texte", default="boombass.net")
    ap.add_argument("--rom", default=str(Path.home() / ".local/share/vice/C64/chargen-901225-01.bin"))
    a = ap.parse_args()
    rom = Path(a.rom).read_bytes()[0x800:0x1000]          # jeu minuscule
    cols = 2 * len(a.texte)
    if cols > 40:
        raise SystemExit("texte trop long : %d colonnes" % cols)
    px = [[0] * (cols * 8) for _ in range(24)]
    for i, ch in enumerate(a.texte):
        g = rom[screen_code(ch) * 8: screen_code(ch) * 8 + 8]
        for y in range(24):
            for x in range(16):
                px[y][i * 16 + x] = (g[y // 3] >> (7 - x // 2)) & 1
    chars, index, grid = [], {}, []
    for cy in range(3):
        row = []
        for cx in range(cols):
            cell = tuple(sum(px[cy * 8 + y][cx * 8 + x] << (7 - x) for x in range(8)) for y in range(8))
            if not any(cell):
                row.append(32)
                continue
            if cell not in index:
                if len(chars) >= len(FREE):
                    raise SystemExit("trop de caractères différents (%d codes libres)" % len(FREE))
                index[cell] = FREE[len(chars)]
                chars.append(cell)
            row.append(index[cell])
        grid.append(row)
    head = "// généré par tools/mkbig.py (texte %r, jeu minuscule agrandi 2 x 3) : ne pas modifier" % a.texte
    (ROOT / "src" / "big_size.inc").write_text("\n".join([head, ".const BIG_W = %d" % cols, ".const BIG_H = 3",
                                                         ".const BIG_N = %d" % len(chars)]) + "\n")
    out = [head, "big_code:", "        .byte " + ", ".join("$%02X" % FREE[i] for i in range(len(chars))),
           "big_chars:"]
    out += ["        .byte " + ", ".join("$%02X" % v for v in c) for c in chars]
    out.append("big_map:")
    out += ["        .byte " + ", ".join("$%02X" % v for v in row) for row in grid]
    (ROOT / "src" / "big.inc").write_text("\n".join(out) + "\n")
    print("%d colonnes, %d caractères" % (cols, len(chars)))


if __name__ == "__main__":
    main()
