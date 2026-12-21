# Installing Focusbloom

Focusbloom is a single Nim web application. Setup is three steps, none of them
interactive.

## 1. Prerequisites (install these with your system package manager)

| Requirement | Why | Check |
| --- | --- | --- |
| Nim 2.0 or newer | compiles the app | `nim --version` |
| nimble | dependency manager shipped with Nim | `nimble --version` |
| A C compiler (`gcc` or `clang`) | Nim compiles to C | `cc --version` |
| SQLite 3 development library (`libsqlite3`) | `db_connector` links against it | `ldconfig -p \| grep sqlite3` |

Nothing else is needed: no Docker, no database server, no external services, no
network access at runtime. `install.sh` never uses `sudo` or a system package
manager — it only runs `nimble` for the project's own dependencies.

## 2. Install (dependencies → build → schema → demo data)

```bash
sh install.sh
```

What it does, in order:

1. copies `.env.example` to `.env` when there is no `.env` (all values optional;
   the app loads that file at startup and the process environment wins);
2. `nimble build -y --silent` — resolves `jester`, `db_connector` and
   `nimcrypto`, then compiles `./focusbloom` at the project root;
3. `bash seed.sh` — compiles the seed command, creates `focusbloom.db`, applies
   the schema and inserts the demo ledger (idempotent; safe to re-run);
4. exits. The installer never starts the server.

## 3. Run

```bash
sh start.sh                     # http://0.0.0.0:5000
PORT=8080 sh start.sh           # or pick a port
FOCUSBLOOM_DB=./data/app.db sh start.sh
```

`start.sh` builds the binary first if it is missing and then `exec`s it, so the
server stays in the foreground on `0.0.0.0:$PORT`.

The app also self-heals on every boot: it opens/creates the database, applies the
schema, enables WAL and foreign keys, and seeds the demo ledger if it is empty.
A warm container that skipped `install.sh` still comes up with a working app.

## Demo account

```
email:    cenius@cenius.ai
password: cenius
```

The same credentials are printed on the landing page and on the login card, and
`/login?demo=1` pre-fills them. They are hashed through the same PBKDF2 path as
any other account. Remove the demo user and its seeded rows before exposing a
real deployment.

## Verify the installation

```bash
curl -s http://127.0.0.1:5000/health          # -> ok
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:5000/   # -> 200
npm 2>/dev/null; nimble test                  # unit + HTTP test suite
bash scripts/smoke.sh http://127.0.0.1:5000   # end-to-end curl walkthrough
```

## Configuration

| Variable | Default | Notes |
| --- | --- | --- |
| `PORT` | `5000` | HTTP port, bound on `0.0.0.0` |
| `FOCUSBLOOM_DB` | `./focusbloom.db` | SQLite file; the parent directory is created if needed |

No secrets are required: session tokens are random 256-bit values stored as
SHA-256 digests, so there is no signing key to configure.

## Troubleshooting

- **`MISSING TOOLCHAIN: nim`** — install Nim 2.0+ (nimble ships with it) and
  re-run `sh install.sh`.
- **`could not load: libsqlite3.so`** — install the SQLite development package
  for your distribution.
- **`nimble build` cannot reach the network** — dependencies must be fetched
  once; after that the built binary runs fully offline.
- **Port already in use** — `PORT=5055 sh start.sh`, or stop the process holding
  the port.
- **Reset the demo data** — stop the app, delete `focusbloom.db*`, start again
  (the schema and demo ledger are recreated on boot).
