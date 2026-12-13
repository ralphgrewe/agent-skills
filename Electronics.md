# Electronics — KiCAD MCP server in Mistral Vibe

This wires the [KiCAD-MCP-Server](https://github.com) (source at
`~/source/KiCAD-MCP-Server`) into Mistral Vibe CLI as a stdio MCP server named
`kicad`, giving electronics/PCB-design tasks first-class tool access
(`mcp_kicad_*` tools).

## Prerequisites

- **Node.js** — v26 is installed on this machine (`node` on PATH).
- **KiCAD** — installed on this machine as a **snap** (`/snap/kicad/current/...`).
- **The MCP server built** — `dist/index.js` must exist in
  `~/source/KiCAD-MCP-Server`. If missing, build it there first:
  ```bash
  cd ~/source/KiCAD-MCP-Server && npm install && npm run build
  ```
  (Do not commit `dist/` or `node_modules/` — they live in the server repo, not here.)

## Activation (two equivalent paths)

### Path A — paste the TOML snippet

Append the `[[mcp_servers]]` block from [`./MCP/kicad-mcp.toml`](./MCP/kicad-mcp.toml)
to `~/.vibe/config.toml`. **Append — never overwrite**: the file already holds
other settings (e.g. `theme`, `[tools.bash]` allowlist). Back it up first:

```bash
cp ~/.vibe/config.toml /tmp/vibe-config-backup.toml
```

### Path B — CLI command

```bash
vibe mcp add kicad --transport stdio --command node \
  --arg /home/ralph/source/KiCAD-MCP-Server/dist/index.js \
  --env NODE_ENV=production \
  --env LOG_LEVEL=info \
  --env KICAD_AUTO_LAUNCH=false \
  --env KICAD_MCP_DEV=0 \
  --env PYTHONPATH=/snap/kicad/current/usr/lib/python3/dist-packages:/snap/kicad/current/usr/share/kicad/scripting/plugins
```

Both paths write the same entry into `~/.vibe/config.toml`.

## PYTHONPATH — platform caveat

`PYTHONPATH` must point at **this machine's** KiCAD Python modules, and the
correct value depends on how KiCAD was installed:

| Install | PYTHONPATH |
|---|---|
| Linux **snap** (this machine) | `/snap/kicad/current/usr/lib/python3/dist-packages:/snap/kicad/current/usr/share/kicad/scripting/plugins` |
| Linux **deb** (upstream examples) | `/usr/lib/kicad/lib/python3/dist-packages` |
| Windows | `C:\Program Files\KiCad\10.0\lib\python3\dist-packages` (or `%LOCALAPPDATA%\Programs\KiCad\...`) |
| macOS | `/Applications/KiCad/KiCad.app/Contents/Frameworks/Python.framework/Versions/3.9/lib/python3.9/site-packages` |

The upstream Linux example's `/usr/lib/kicad/...` does **not** exist on this
machine — KiCAD here is snap-installed at `/snap/kicad/current`.

For the **interpreter detection order** the server applies (venv →
`KICAD_PYTHON` → KiCad bundled Python → `which python3` → common system
paths), see [Python interpreter setup](#python-interpreter-setup) below —
that section also covers the snap segfault and the recommended setup. See
also the "Platform-specific PYTHONPATH" / "Linux Python Detection" sections of
`~/source/KiCAD-MCP-Server/README.md`. You can verify the path with:

```bash
python3 -c "import pcbnew; print(pcbnew.GetBuildVersion())"
```

For which **interpreter** the server should use (and why the wrong one
segfaults on snap-installed KiCad), see
[Python interpreter setup](#python-interpreter-setup) below.

## Python interpreter setup

The MCP server spawns a Python worker (`kicad_interface.py`) to drive KiCad.
Getting the **right** interpreter matters more than getting *a* interpreter: on
this machine the snap-installed KiCad links against **libpython3.12**, while the
system `python3` is 3.14 — mixing the two segfaults the worker on startup.

### Detection order (upstream server)

The server picks its Python in this priority order (see "Linux Python
Detection" in `~/source/KiCAD-MCP-Server/README.md`):

1. **Virtual environment** — `venv/bin/python` or `.venv/bin/python` in the server repo (highest priority)
2. **`KICAD_PYTHON` env var** — explicit override for non-standard installs
3. **KiCad bundled Python** — `/usr/lib/kicad/bin/python3` and friends (deb installs only)
4. **`which python3`** — system Python
5. **Common system paths** — `/usr/bin/python3`, `/bin/python3`

### The snap problem

A snap-installed KiCad ships **no `python3` binary** and keeps its libraries
under `/snap/kicad/current/...`, so auto-detection fails here:

- Step 3 finds nothing (no `/usr/lib/kicad/bin/python3` exists).
- Steps 4–5 resolve to the system `python3` (3.14 on this machine) →
  **segfault** when loading the snap's `_pcbnew.so` against libpython3.12.

### Recommended setup for snap-installed KiCad

**Option A — venv (recommended).** A venv decouples the MCP server from system
Python version skew: create it with a python3.12 matching the snap's libpython
(the gnome-46-2404 snap ships one at `/snap/gnome-46-2404/current/usr/bin/python3.12`),
then detection step 1 picks it up automatically — no `KICAD_PYTHON` needed:

```bash
/snap/gnome-46-2404/current/usr/bin/python3.12 -m venv ~/source/KiCAD-MCP-Server/venv
~/source/KiCAD-MCP-Server/venv/bin/pip install -r ~/source/KiCAD-MCP-Server/python/requirements.txt
```

**Option B — `KICAD_PYTHON` wrapper (this machine's current workaround).** Point
`KICAD_PYTHON` at a wrapper that execs a snap-compatible python3.12, e.g.
`~/.local/bin/python3`:

```sh
#!/bin/sh
export PYTHONPATH="/home/ralph/.local/lib/py312-site${PYTHONPATH:+:$PYTHONPATH}"
exec /snap/gnome-46-2404/current/usr/bin/python3.12 "$@"
```

with this in the `kicad` server's env block in `~/.vibe/config.toml`:

```toml
KICAD_PYTHON = "/home/ralph/.local/bin/python3"
```

Auto-detection alone (steps 3–5) is **not** sufficient for snap installs —
always use option A or B.

### Running `pcbnew` outside the snap — the `kicad-python` helper

Track wiping and on-disk board verification need `pcbnew` in a plain shell,
outside the MCP server. Use the helper in this repo:

```bash
scripts/kicad-python.sh -c "import pcbnew; print(pcbnew.GetBuildVersion())"
scripts/kicad-python.sh wipe_tracks.py board.kicad_pcb
```

`scripts/kicad-python.sh` sets `LD_LIBRARY_PATH` (kicad + gnome + mesa snap
lib dirs — wx, libpython, GL) and `PYTHONPATH` (the snap's `dist-packages` +
scripting plugins), then execs the snap-compatible python3.12. Snap revisions
are followed via the `/current` symlinks; pin a revision with
`KICAD_SNAP` / `GNOME_SNAP` / `MESA_SNAP`, or override the interpreter with
`KICAD_PYTHON_BIN`. Every snap path baked into the environment is validated up
front — a missing snap fails immediately with a message naming the missing path
and the env var to override, instead of a late `ModuleNotFoundError`.
`--print-env` prints the constructed environment without running anything.
One-liner equivalent:

```bash
LD_LIBRARY_PATH=/snap/kicad/current/usr/lib:/snap/kicad/current/usr/lib/x86_64-linux-gnu:/snap/gnome-46-2404/current/usr/lib/x86_64-linux-gnu:/snap/mesa-2404/current/usr/lib/x86_64-linux-gnu \
PYTHONPATH=/snap/kicad/current/usr/lib/python3/dist-packages:/snap/kicad/current/usr/share/kicad/scripting/plugins \
/snap/gnome-46-2404/current/usr/bin/python3.12 -c "import pcbnew; print(pcbnew.GetBuildVersion())"
```

### Startup self-check and recovery

After changing any interpreter config, verify before reloading Vibe:

```bash
# Check 1 — snap-side, under the helper's snap-only environment: the
# interpreter must match the snap's libpython (3.12.x) and import pcbnew:
scripts/kicad-python.sh -c "import sys, pcbnew; print(sys.version.split()[0], pcbnew.GetBuildVersion())"

# Check 2 — server-side, under the MCP server's ACTUAL interpreter (the one
# the worker process uses). With the recommended venv setup that is the
# venv's python, NOT the helper's snap-only PYTHONPATH (kicad-skip lives in
# the server venv, so `kicad-python.sh -c "import skip"` would wrongly fail):
~/source/KiCAD-MCP-Server/venv/bin/python -c "import skip"
# With the KICAD_PYTHON wrapper fallback, use that interpreter instead:
"$KICAD_PYTHON" -c "import skip"
```

If the MCP worker segfaulted earlier, a stale process may linger and hold the
stdio channel — kill it before restarting Vibe:

```bash
pkill -f kicad_interface.py
```

## Snap limitations: private `/tmp` and KiCad version skew

Two constraints bite when combining the snap-installed KiCad with `kicad-cli`
alongside the MCP server:

- **Private `/tmp`:** the snap's confinement gives `kicad-cli` a private tmp
  directory, so it **cannot write output files to `/tmp`** — DRC/ERC reports
  and other generated files must go under the **project directory** (e.g.
  `kicad/drc.json`), and should be cleaned up before committing.
- **Version skew:** a KiCad 9 snap (9.0.7) cannot load schematics written by
  KiCad 10 (`version 20260101`) — `kicad-cli sch ...` fails with "Failed to
  load schematic". Read schematics and run ERC through the MCP tools
  (`mcp_kicad_*`) instead; `kicad-cli pcb drc` on the `.kicad_pcb` is the only
  `kicad-cli` command that is safe. See the "KiCad version skew rule" callout
  in `mistral-electronics-pcb-designer/SKILL.md`.

## Optional credentials (JLCPCB / Digi-Key)

Real-time part lookup can use API credentials supplied via a `.env` file in the
**server root** (`~/source/KiCAD-MCP-Server/.env`, copy from `.env.example`):

- `JLCPCB_APP_ID` / `JLCPCB_API_KEY` / `JLCPCB_API_SECRET` — from your JLCPCB
  account (Account → API Management). Without them, JLCPCB lookup falls back to
  the local snapshot database.
- `DIGIKEY_CLIENT_ID` / `DIGIKEY_CLIENT_SECRET` — from a **Production** app at
  developer.digikey.com with Product Information V4 enabled (a Sandbox app
  fails authentication).

**Never commit real credentials** — `.env` is gitignored in the server repo;
keep values out of this repo entirely.

## Verification

1. Reload the config: run `/reload` in the Vibe CLI (or restart Vibe).
2. List MCP servers: `vibe mcp` / the `/mcp` slash command shows `kicad`
   (this CLI version exposes `vibe mcp add` / `vibe mcp remove`; inside a
   session, `/mcp` lists servers).
3. Confirm the tools appear as `mcp_kicad_*` in the session's tool list.
4. Confirm a clean stdio handshake — the server starts without crashing (check
   `~/.vibe/logs/vibe.log` if a tool call fails).

# ngspice simulation by MCP

This wires the [ltspice-mcp](https://github.com/cognitohazard/ltspice-mcp) MCP
server into Mistral Vibe CLI as a stdio MCP server named **`spice`**, giving
SPICE circuit-simulation tasks first-class tool access (`mcp_spice_*` tools).
On this machine only **ngspice 45.2** is installed (`/usr/bin/ngspice`, no
LTspice), so the server drives **ngspice** with netlists (`.cir`); `.asc`
schematic editing is LTspice-only and out of scope.

The server is named `spice` — never `ltspice`, which collides with LTspice's
own MCP server per the upstream docs.

## Prerequisites

- **uv / uvx** — installed on this machine (`uvx` on PATH); the server is run
  straight from PyPI, no local clone or venv needed.
- **Python ≥ 3.11** — required by ltspice-mcp (this machine has Python 3.14).
- **ngspice on PATH** — `/usr/bin/ngspice` (ngspice 45.2). LTspice is not
  installed and not required for ngspice use.

## Activation (two equivalent paths)

### Path A — paste the TOML snippet

Append the `[[mcp_servers]]` block from [`./MCP/spice-mcp.toml`](./MCP/spice-mcp.toml)
to `~/.vibe/config.toml`. **Append — never overwrite**: the file already holds
other settings (e.g. `theme`, the `kicad` server). Back it up first:

```bash
cp ~/.vibe/config.toml /tmp/vibe-config-backup.toml
```

### Path B — CLI command

```bash
vibe mcp add spice --transport stdio --command uvx --arg ltspice-mcp
```

Both paths write the same entry into `~/.vibe/config.toml`.

## Verification

1. Reload the config: run `/reload` in the Vibe CLI (or restart Vibe).
2. List MCP servers: `vibe mcp` / the `/mcp` slash command shows `spice`
   (this CLI version exposes `vibe mcp add` / `vibe mcp remove`; inside a
   session, `/mcp` lists servers).
3. Confirm the tools appear as `mcp_spice_*` in the session's tool list.
4. Confirm a clean stdio handshake — the server starts without crashing (check
   `~/.vibe/logs/vibe.log` if a tool call fails).

## Usage rule (agent instruction)

**Always use the `spice` MCP server for SPICE simulation.** Do **not** invoke
`ngspice` from the shell, and do **not** hand-parse `.raw` / `.wrdata` output
files — let the `mcp_spice_*` tools run the simulation and interpret the
results.

## Housekeeping

The server keeps its job/result files in a `.ltspice-mcp/` working directory —
add `.ltspice-mcp/` to `.gitignore` so simulation artifacts are never
committed.

## Electronics skills

Three Vibe skills in this repo build on these MCP servers to take an
electronics design from request to PCB layout (issue #18):

- **`mistral-electronics-product-manager`** — refines a design request into a
  structured spec with target specs, constraints, and per-sub-step acceptance
  criteria.
- **`mistral-electronics-circuit-designer`** — writes the ngspice netlist,
  simulates and optimizes via `mcp_spice_*` until the acceptance criteria
  pass, then exports the validated circuit as a KiCAD schematic via
  `mcp_kicad_*`.
- **`mistral-electronics-pcb-designer`** — takes the validated KiCAD schematic
  and produces the PCB layout (placement, routing, DRC) via `mcp_kicad_*`.

Typical flow: PM → circuit-designer → pcb-designer. See the
"Electronics Skills" section in [`README.md`](./README.md) for installation.