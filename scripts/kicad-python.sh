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
# See the "Python interpreter setup" section in Electronics.md.
set -euo pipefail

KICAD_SNAP="${KICAD_SNAP:-/snap/kicad/current}"
GNOME_SNAP="${GNOME_SNAP:-/snap/gnome-46-2404/current}"
MESA_SNAP="${MESA_SNAP:-/snap/mesa-2404/current}"

# The snap-compatible interpreter: the gnome snap ships python3.12, matching
# the libpython3.12 the KiCad snap links against. NOT the system python3.
PYTHON_BIN="${KICAD_PYTHON_BIN:-${GNOME_SNAP}/usr/bin/python3.12}"

export LD_LIBRARY_PATH="${KICAD_SNAP}/usr/lib:${KICAD_SNAP}/usr/lib/x86_64-linux-gnu:${GNOME_SNAP}/usr/lib/x86_64-linux-gnu:${MESA_SNAP}/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export PYTHONPATH="${KICAD_SNAP}/usr/lib/python3/dist-packages:${KICAD_SNAP}/usr/share/kicad/scripting/plugins${PYTHONPATH:+:${PYTHONPATH}}"

if [[ ! -x "${PYTHON_BIN}" ]]; then
    echo "kicad-python.sh: interpreter not found: ${PYTHON_BIN}" >&2
    echo "Set KICAD_PYTHON_BIN to a python3.12 compatible with the KiCad snap." >&2
    exit 1
fi

exec "${PYTHON_BIN}" "$@"
