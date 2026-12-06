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

If a Python virtual environment exists in the server repo, the server
auto-detects Python without `PYTHONPATH` (detection order: venv →
`KICAD_PYTHON` env var → KiCAD bundled Python → `which python3` → common system
paths). See the "Platform-specific PYTHONPATH" / "Linux Python Detection"
sections of `~/source/KiCAD-MCP-Server/README.md`. You can verify the path with:

```bash
python3 -c "import pcbnew; print(pcbnew.GetBuildVersion())"
```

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
