#!/usr/bin/env bash
# Tests for kicad-python.sh. No real snaps required: the happy-path cases
# build fake snap directory trees in a temp dir and use KICAD_PYTHON_BIN
# fakes (e.g. /bin/true) or --print-env, so these tests run on any machine.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/kicad-python.sh"
BASH_BIN="$(command -v bash)"

TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

# Fake snap tree with every subpath kicad-python.sh validates/uses.
mk_fake_snaps() {
  local root="$1"
  K="$root/kicad"; G="$root/gnome"; M="$root/mesa"
  mkdir -p "$K/usr/lib/x86_64-linux-gnu" \
           "$K/usr/lib/python3/dist-packages" \
           "$K/usr/share/kicad/scripting/plugins" \
           "$G/usr/lib/x86_64-linux-gnu" \
           "$G/usr/bin" \
           "$M/usr/lib/x86_64-linux-gnu"
  # a fake snap-compatible interpreter
  printf '#!/usr/bin/env bash\nexit 0\n' > "$G/usr/bin/python3.12"
  chmod +x "$G/usr/bin/python3.12"
}

FAKE="$TMP_ROOT/fake"
mk_fake_snaps "$FAKE"

PASS=0
FAIL=0

check() {
  # check <desc> <expected_exit:0|nonzero> <grep_for> <output> <exit_code>
  local desc="$1" want="$2" grep_for="$3" output="$4" exit_code="$5"
  if [[ "$want" == "0" ]]; then
    if [[ "$exit_code" -eq 0 ]] && grep -q "$grep_for" <<<"$output"; then
      echo "PASS: $desc"; PASS=$((PASS + 1))
    else
      echo "FAIL: $desc (exit=$exit_code)"; echo "  output: $output"; FAIL=$((FAIL + 1))
    fi
  else
    if [[ "$exit_code" -ne 0 ]] && grep -q "$grep_for" <<<"$output"; then
      echo "PASS: $desc"; PASS=$((PASS + 1))
    else
      echo "FAIL: $desc (exit=$exit_code)"; echo "  output: $output"; FAIL=$((FAIL + 1))
    fi
  fi
}

# run <extra env as KEY=VAL...> -- <script args...>
run() {
  local envs=()
  while [[ "$1" != "--" ]]; do envs+=("$1"); shift; done
  shift
  env -i PATH="$(dirname "$BASH_BIN"):/usr/bin:/bin" HOME="$HOME" "${envs[@]}" \
    "$BASH_BIN" "$SCRIPT" "$@" 2>&1
}

# 1. Syntax check
out=$("$BASH_BIN" -n "$SCRIPT" 2>&1); ec=$?
if [[ "$ec" -eq 0 ]]; then
  echo "PASS: bash -n syntax check"; PASS=$((PASS + 1))
else
  echo "FAIL: bash -n syntax check (exit=$ec)"; echo "  output: $out"; FAIL=$((FAIL + 1))
fi

# 2. Missing snap dir -> early, clear error naming path and KICAD_SNAP
out=$(run KICAD_SNAP="$TMP_ROOT/no-such-kicad" \
          GNOME_SNAP="$FAKE/gnome" MESA_SNAP="$FAKE/mesa" -- -c pass); ec=$?
check "missing KICAD_SNAP dir -> error names missing path" nonzero \
  "$TMP_ROOT/no-such-kicad" "$out" "$ec"
check "missing KICAD_SNAP dir -> error names KICAD_SNAP override" nonzero \
  "KICAD_SNAP" "$out" "$ec"

# 2b. Snap dir exists but a used subpath is missing
BROKEN_K="$TMP_ROOT/broken-kicad"
mkdir -p "$BROKEN_K/usr/lib/x86_64-linux-gnu"
out=$(run KICAD_SNAP="$BROKEN_K" \
          GNOME_SNAP="$FAKE/gnome" MESA_SNAP="$FAKE/mesa" -- -c pass); ec=$?
check "KICAD_SNAP missing dist-packages subpath -> error names it" nonzero \
  "dist-packages" "$out" "$ec"

# 3. Missing interpreter -> clear error naming KICAD_PYTHON_BIN
out=$(run KICAD_SNAP="$FAKE/kicad" GNOME_SNAP="$FAKE/gnome" MESA_SNAP="$FAKE/mesa" \
          KICAD_PYTHON_BIN="$TMP_ROOT/no-such-python" -- -c pass); ec=$?
check "missing interpreter -> error names the path" nonzero \
  "$TMP_ROOT/no-such-python" "$out" "$ec"
check "missing interpreter -> error names KICAD_PYTHON_BIN override" nonzero \
  "KICAD_PYTHON_BIN" "$out" "$ec"

# 4. Happy path without real snaps: --print-env shows constructed env
out=$(run KICAD_SNAP="$FAKE/kicad" GNOME_SNAP="$FAKE/gnome" MESA_SNAP="$FAKE/mesa" \
          KICAD_PYTHON_BIN=/bin/true -- --print-env); ec=$?
check "--print-env exits 0" 0 "PYTHON_BIN=/bin/true" "$out" "$ec"
check "--print-env LD_LIBRARY_PATH has all three snap lib dirs" 0 \
  "LD_LIBRARY_PATH=$FAKE/kicad/usr/lib:$FAKE/kicad/usr/lib/x86_64-linux-gnu:$FAKE/gnome/usr/lib/x86_64-linux-gnu:$FAKE/mesa/usr/lib/x86_64-linux-gnu" \
  "$out" "$ec"
check "--print-env PYTHONPATH has dist-packages + plugins" 0 \
  "PYTHONPATH=$FAKE/kicad/usr/lib/python3/dist-packages:$FAKE/kicad/usr/share/kicad/scripting/plugins" \
  "$out" "$ec"

# 4b. Happy path exec: fake interpreter runs and exits 0
out=$(run KICAD_SNAP="$FAKE/kicad" GNOME_SNAP="$FAKE/gnome" MESA_SNAP="$FAKE/mesa" \
          KICAD_PYTHON_BIN=/bin/true -- -c "import pcbnew"); ec=$?
if [[ "$ec" -eq 0 ]]; then
  echo "PASS: exec path runs KICAD_PYTHON_BIN fake successfully"
  PASS=$((PASS + 1))
else
  echo "FAIL: exec path runs KICAD_PYTHON_BIN fake successfully (exit=$ec)"
  echo "  output: $out"
  FAIL=$((FAIL + 1))
fi

# 4c. Default interpreter resolved from GNOME_SNAP (fake python3.12 exists)
out=$(run KICAD_SNAP="$FAKE/kicad" GNOME_SNAP="$FAKE/gnome" MESA_SNAP="$FAKE/mesa" \
          -- --print-env); ec=$?
check "default interpreter comes from GNOME_SNAP python3.12" 0 \
  "PYTHON_BIN=$FAKE/gnome/usr/bin/python3.12" "$out" "$ec"

echo ""
echo "$PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
