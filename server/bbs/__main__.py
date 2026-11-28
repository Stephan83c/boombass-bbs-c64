"""python3 -m bbs [--port 6480] [--db bbs.db] [--dir .]"""

from __future__ import annotations

import argparse
import asyncio
import logging

from .server import Reglages, lancer


def main() -> None:
    p = argparse.ArgumentParser(description="Serveur du BBS boombass.net")
    p.add_argument("--host", default="0.0.0.0")
    p.add_argument("--port", type=int, default=6480)
    p.add_argument("--db", default="bbs.db")
    p.add_argument("--dir", default=".", help="dossier de banned_*.txt et files/")
    a = p.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")

    async def run():
        serveur, _ = await lancer(a.host, a.port, Reglages(db=a.db, dossier=a.dir))
        logging.info("BBS en écoute sur %s:%d", a.host, a.port)
        async with serveur:
            await serveur.serve_forever()

    try:
        asyncio.run(run())
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
