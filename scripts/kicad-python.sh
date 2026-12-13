#!/usr/bin/env bash
# kicad-python.sh — run Python against the snap-installed KiCad from OUTSIDE the snap.
#
# Why this exists: the KiCad snap ships no `python3` binary and links against
# libpython3.12 (provided by the gnome-46-2404 snap). A newer system python3
# (e.g. 3.14) segfaults when loading the snap's `_pcbnew.so` against that
# libpython. This script sets the environment so the snap-compatible
# interpreter can import `pcbnew` directly:
#
#   - LD_LIBRARY_PATH: kicad + gnome + mesa snap lib dirs (wx, libpython, GL)
#   - PYTHONPATH:      the snap's python3 dist-packages + scripting plugins
#
# Use it for track wiping and on-disk board verification, e.g.:
#
#   scripts/kicad-python.sh -c "import pcbnew; print(pcbnew.GetBuildVersion())"
#   scripts/kicad-python.sh wipe_tracks.py board.kicad_pcb
#
# Snap revisions are followed via the `/current` symlink; pin a revision by
# setting KICAD_SNAP/GNOME_SNAP/MESA_SNAP (e.g. /snap/kicad/22).
# Override the interpreter with KICAD_PYTHON_BIN if needed.
#
# `--print-env` prints the constructed PYTHON_BIN / LD_LIBRARY_PATH /
# PYTHONPATH without executing anything (useful for debugging and tests).
#
# See the "Python interpreter setup" section in Electronics.md.
set -euo pipefail

KICAD_SNAP="${KICAD_SNAP:-/snap/kicad/current}"
GNOME_SNAP="${GNOME_SNAP:-/snap/gnome-46-2404/current}"
MESA_SNAP="${MESA_SNAP:-/snap/mesa-2404/current}"

# The snap-compatible interpreter: the gnome snap ships python3.12, matching
# the libpython3.12 the KiCad snap links against. NOT the system python3.
PYTHON_BIN="${KICAD_PYTHON_BIN:-${GNOME_SNAP}/usr/bin/python3.12}"

PRINT_ENV=0
if [[ "${1:-}" == "--print-env" ]]; then
    PRINT_ENV=1
    shift
fi

# Every snap path we bake into the environment is validated up front, so a
# missing/wrong snap fails here with a clear message instead of late with an
# opaque ModuleNotFoundError.
require_path() {
    # require_path <path> <env var> <env var value> <hint>
    local path="$1" env_var="$2" env_val="$3" hint="$4"
    if [[ ! -e "$path" ]]; then
        echo "kicad-python.sh: missing path: ${path}" >&2
        echo "  (from ${env_var}=${env_val})" >&2
        echo "  ${hint}" >&2
        exit 1
    fi
}

require_path "${KICAD_SNAP}" KICAD_SNAP "${KICAD_SNAP}" \
    "Is the KiCad snap installed? Point KICAD_SNAP at it, e.g. KICAD_SNAP=/snap/kicad/22."
require_path "${KICAD_SNAP}/usr/lib" KICAD_SNAP "${KICAD_SNAP}" \
    "KICAD_SNAP does not look like a KiCad snap root (usr/lib missing)."
require_path "${KICAD_SNAP}/usr/lib/x86_64-linux-gnu" KICAD_SNAP "${KICAD_SNAP}" \
    "KICAD_SNAP does not look like a KiCad snap root (usr/lib/x86_64-linux-gnu missing)."
require_path "${KICAD_SNAP}/usr/lib/python3/dist-packages" KICAD_SNAP "${KICAD_SNAP}" \
    "KICAD_SNAP has no usr/lib/python3/dist-packages — cannot build PYTHONPATH."
require_path "${KICAD_SNAP}/usr/share/kicad/scripting/plugins" KICAD_SNAP "${KICAD_SNAP}" \
    "KICAD_SNAP has no usr/share/kicad/scripting/plugins — cannot build PYTHONPATH."

require_path "${GNOME_SNAP}" GNOME_SNAP "${GNOME_SNAP}" \
    "Is the gnome-46-2404 snap installed? Point GNOME_SNAP at it, e.g. GNOME_SNAP=/snap/gnome-46-2404/123."
require_path "${GNOME_SNAP}/usr/lib/x86_64-linux-gnu" GNOME_SNAP "${GNOME_SNAP}" \
    "GNOME_SNAP does not look like a gnome snap root (usr/lib/x86_64-linux-gnu missing)."

require_path "${MESA_SNAP}" MESA_SNAP "${MESA_SNAP}" \
    "Is the mesa-2404 snap installed? Point MESA_SNAP at it, e.g. MESA_SNAP=/snap/mesa-2404/456."
require_path "${MESA_SNAP}/usr/lib/x86_64-linux-gnu" MESA_SNAP "${MESA_SNAP}" \
    "MESA_SNAP does not look like a mesa snap root (usr/lib/x86_64-linux-gnu missing)."

if [[ -z "${KICAD_PYTHON_BIN:-}" ]]; then
    require_path "${PYTHON_BIN}" KICAD_PYTHON_BIN "(unset, defaulting to GNOME_SNAP's python3.12)" \
        "The gnome snap ships the snap-compatible python3.12. Set KICAD_PYTHON_BIN to override the interpreter."
fi

export LD_LIBRARY_PATH="${KICAD_SNAP}/usr/lib:${KICAD_SNAP}/usr/lib/x86_64-linux-gnu:${GNOME_SNAP}/usr/lib/x86_64-linux-gnu:${MESA_SNAP}/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export PYTHONPATH="${KICAD_SNAP}/usr/lib/python3/dist-packages:${KICAD_SNAP}/usr/share/kicad/scripting/plugins${PYTHONPATH:+:${PYTHONPATH}}"

if [[ "$PRINT_ENV" -eq 1 ]]; then
    echo "PYTHON_BIN=${PYTHON_BIN}"
    echo "LD_LIBRARY_PATH=${LD_LIBRARY_PATH}"
    echo "PYTHONPATH=${PYTHONPATH}"
    exit 0
fi

if [[ ! -x "${PYTHON_BIN}" ]]; then
    echo "kicad-python.sh: interpreter not found or not executable: ${PYTHON_BIN}" >&2
    echo "Set KICAD_PYTHON_BIN to a python3.12 compatible with the KiCad snap." >&2
    exit 1
fi

exec "${PYTHON_BIN}" "$@"
