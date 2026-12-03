"""Alphabet du C64 (jeu minuscule) : nettoyage et découpage des textes.

Sur le fil : ASCII 32-126 sauf { } | ~ \\ ^ _ ` (voir docs/protocole.md).
"""

from __future__ import annotations

import re
import unicodedata

INTERDITS = set("{}|~\\^_`")

_REMPLACEMENTS = {
    "{": "(", "}": ")", "|": "/", "\\": "/", "~": "-", "_": "-", "^": "'", "`": "'",
    "’": "'", "‘": "'", "‚": "'", "“": '"', "”": '"', "„": '"', "«": '"', "»": '"',
    "–": "-", "—": "-", "…": "...", "œ": "oe", "Œ": "OE", "æ": "ae", "Æ": "AE", "ß": "ss",
    " ": " ", " ": " ", "\t": " ",
}


def permis(c: str) -> bool:
    return " " <= c <= "~" and c not in INTERDITS


def nettoyer(texte: str) -> str:
    """Ramène un texte quelconque à l'alphabet du C64 (sans fin de ligne)."""
    sortie = []
    for c in texte:
        if permis(c):
            sortie.append(c)
        elif c in _REMPLACEMENTS:
            sortie.append(_REMPLACEMENTS[c])
        elif c in "\r\n":
            sortie.append(" ")
        else:
            base = unicodedata.normalize("NFKD", c)
            base = "".join(b for b in base if not unicodedata.combining(b))
            sortie.append(base if base and all(permis(b) for b in base) else "?")
    return "".join(sortie)


def couper(ligne: str, largeur: int) -> list[str]:
    """Coupe une ligne aux espaces (ou au milieu d'un mot trop long) ; jamais de liste vide."""
    ligne = ligne.rstrip()
    if len(ligne) <= largeur:
        return [ligne]
    morceaux = []
    while len(ligne) > largeur:
        pos = ligne.rfind(" ", 0, largeur + 1)
        if pos <= 0:
            morceaux.append(ligne[:largeur])
            ligne = ligne[largeur:]
        else:
            morceaux.append(ligne[:pos].rstrip())
            ligne = ligne[pos + 1:]
    morceaux.append(ligne)
    return morceaux


def censurer(texte: str, mots: list[str]) -> str:
    """Remplace les mots bannis (mot entier, sans tenir compte de la casse) par des '*'."""
    for mot in mots:
        texte = re.sub(r"\b" + re.escape(mot) + r"\b", lambda m: "*" * len(m.group(0)), texte,
                       flags=re.IGNORECASE)
    return texte


PSEUDO = re.compile(r"[A-Za-z0-9-]{3,12}")
NOM_FICHIER = re.compile(r"[a-z0-9.-]{1,16}")


def pseudo_valide(pseudo: str) -> bool:
    return bool(PSEUDO.fullmatch(pseudo))


def mot_de_passe_valide(mdp: str) -> bool:
    return 6 <= len(mdp) <= 16 and all(" " <= c <= "~" and c != "|" for c in mdp)
