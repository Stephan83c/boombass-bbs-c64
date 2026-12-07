# boombass.net, a BBS for the C64 Ultimate

[🇫🇷 Français](README.fr.md) · 🇬🇧 English

A modern bulletin board system for the **Commodore 64 Ultimate**, with its own client written in 6502 assembly.
Unlike a telnet BBS, the server sends **data** (lists, messages, chat lines) and the C64 draws the interface itself:
numbered menus, a local text editor, scrolling, notifications. It talks to the server through the Ultimate's
network interface (UCI/TCP); no modem emulation, no terminal program.

![Welcome screen, captured on a real C64 Ultimate](docs/accueil.png)

*The welcome screen, read from the memory of a real C64 Ultimate through its REST API (`c64/tools/ecran_png.py`).*

- **Forums**: 5 boards, topics and replies, pages of 9 topics / 5 messages.
- **Private mail**: unread counter on the menu, a notification when new mail arrives.
- **Live chat**: 3 rooms (`lobby`, `c64`, `sid`) with the last 10 lines, one colour per nick.
- **Downloads** to the SD card (`/SD/BBS`, or `/USB0/BBS` or `/USB1/BBS`), checksum verified; **R** starts the downloaded program
  right away (it is loaded from the SD card, the BBS logs off cleanly and steps out of the way).
- **Who's online**, automatic reconnection (3, 10 then 20 s), optional automatic login.
- Rainbow theme in the style of the SID Jukebox: giant animated title, rainbow rules.

```
 ┌────────────────┐  text lines, TCP :6480  ┌──────────────────────────┐
 │ server (Python)│ ◄─────────────────────► │ C64 Ultimate             │
 │ server/bbs/    │  FORUMS, READ, SAY, …   │ c64/ (6502, Kick Asm.)   │
 │ SQLite bbs.db  │ ──► T|…, B|…, CHAT|…    │ UCI: TCP + SD card (DOS) │
 └────────────────┘                         └──────────────────────────┘
```

## Connect

1. Download `bbs.prg` from the [latest release](../../releases/latest).
2. On the C64 Ultimate, enable the **Command Interface** (Ultimate menu, *C64 and cartridge settings*) and make sure
   the network is up.
3. Run `bbs.prg` (from the SD card, a USB stick, or the REST API). It connects to `boombass.net`, port 6480.
4. Choose **2 Register a new account** (nick: 3-12 letters, digits or `-`; password: 6-16 characters).

> **Passwords travel unencrypted** between the C64 and the server (there is no TLS on the C64). Do not reuse a
> password that you use anywhere else. On the server they are stored hashed (scrypt).

After a manual login the BBS offers to log you in automatically next time: the nick and password are then kept in
`/SD/BBS/bbs.cfg`, in clear. **4 Forget saved login** on the welcome screen empties that file.

## Keys

| Where | Keys |
|---|---|
| Welcome | **1** log in · **2** register · **3** quit · **4** forget saved login |
| Main menu | **1** Forums · **2** Mail · **3** Chat · **4** Downloads · **5** Who's online · **6** Quit (letters F M C D W Q work too) |
| Lists | **1-9** open an item · cursor up/down + RETURN · cursor left/right: previous/next page · **N** new topic · in Mail: **S** write, **D** delete |
| Reading | cursor up/down scroll · SPACE next screen · cursor left/right: previous/next page of messages · **R** reply |
| Editor | type at the end, RETURN new line, DEL goes back (words wrap at 38 columns) · **F1** send · **F7** cancel |
| Chat | type and RETURN · **F1** change room · **F7** back |
| Downloads | **1-9** download to the SD card · **R** run the downloaded program |

**F7** goes back one screen; only **Q** (Quit) logs off.

## Limits

Titles 30 characters, message lines 38, messages 100 lines, chat lines 72 characters, files 64 KB. Text uses the
C64's lower-case character set: the server converts accents to their base letter and replaces `{ } | ~ \ ^ _ \``.

## Running your own server

Python 3 (tested with 3.13 and 3.14), standard library only.

```sh
cd server
python3 -m bbs --port 6480 --db bbs.db --dir data
```

- `data/files/index.txt`: the files offered for download, one `name|description` per line (names: lower-case
  letters, digits, `.` and `-`, 16 characters at most; files of 64 KB at most, next to `index.txt`). Re-read on
  every request. `deploy/fichier.sh FILE "description" [name]` adds one to a server reached over SSH (checks, upload, index).
- Forums (sysop): `deploy/forum.py` lists, reads, posts, replies, edits (in your editor), renames, moves and deletes
  topics and messages on a server reached over SSH, with the server's own cleaning (C64 alphabet, 38 columns);
  `deploy/forum.py --help`.
- `data/banned_ips.txt`, `data/banned_words.txt`: one entry per line (banned words are replaced by `*`).
- `data/version.txt` (optional): latest client version on the first line (`1.2`), optional message on the second;
  older clients get it in the status bar after logging in.
- Abuse limits (connections per IP, commands per minute, accounts per IP per day, failed logins, messages per hour,
  clients that stop reading): `Reglages` in `server/bbs/server.py`, listed in the protocol document.
- `deploy/bbs.service`: a hardened `systemd --user` unit (read-only code, only `data/db/` writable;
  `systemd-analyze security` exposure 1.5). For it to survive logout, an administrator runs
  `sudo loginctl enable-linger <account>`. `deploy/deployer.sh` is the script used for boombass.net (tests on the
  server before switching over).
- Tests: `python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt && .venv/bin/pytest -q`
  (end-to-end over TCP).

The protocol (plain text lines, `|`-separated fields, one reply per command) is described in
[docs/protocole.md](docs/protocole.md) (in French).

## Building the client

Java and [Kick Assembler](http://theweb.dk/KickAssembler/) 5.25.

```sh
cd c64
make KICKASS=/path/KickAss.jar SERVER=my.server.net PORT=6480     # build/bbs.prg
make deploy ULTIMATE=192.168.1.27                                  # send and run it through the REST API
```

## Folders

| Folder | Contents |
|---|---|
| `server/` | Python server (asyncio, SQLite) and its tests |
| `c64/` | C64 client: `src/` (assembly), `tools/` (screen capture, fault-injection proxy `panne.py`, typing simulator) |
| `deploy/` | systemd unit and deployment script |
| `docs/` | protocol |

`SPEC.md` and `HISTORY.md` (in French) tell how the project was designed and built.

## License

[GPL-3.0](LICENSE) © 2026 Stephan83c.
