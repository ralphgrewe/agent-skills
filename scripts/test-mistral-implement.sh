#!/usr/bin/env bash
# Smoke tests for mistral-implement.sh's guard rails (bad args, missing
# commands, missing MISTRAL_API_KEY, bad repo path) plus stub-based tests
# for the closing behavior (gh issue comment with commit SHA + gh issue close
# on success; no close when no commit is produced). The guard-rail cases
# fail before the script would reach `gh issue view` or `vibe`; the closing
# tests use stub `gh`/`vibe` binaries so they make no network calls, need no
# GitHub auth, and never spend Vibe budget.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/mistral-implement.sh"
BASH_BIN="$(command -v bash)"
GIT_BIN="$(command -v git)"
REAL_BIN_DIR="$(dirname "$GIT_BIN")"

TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

# Stub gh/vibe: they only need to exist and be executable for the
# command-presence check. If a test ever reaches the point of actually
# running the stub `vibe`, that's a bug in the test, not real Vibe usage.
mk_stub() {
  local dir="$1"; shift
  mkdir -p "$dir"
  for name in "$@"; do
    printf '#!/usr/bin/env bash\necho "stub %s should not run in these tests" >&2\nexit 1\n' "$name" > "$dir/$name"
    chmod +x "$dir/$name"
  done
}

FULL_STUBS="$TMP_ROOT/full"
mk_stub "$FULL_STUBS" gh vibe
PATH_FULL="$FULL_STUBS:$REAL_BIN_DIR"

NO_GH_STUBS="$TMP_ROOT/no_gh"
mk_stub "$NO_GH_STUBS" vibe
PATH_NO_GH="$NO_GH_STUBS:$REAL_BIN_DIR"

NO_VIBE_STUBS="$TMP_ROOT/no_vibe"
mk_stub "$NO_VIBE_STUBS" gh
PATH_NO_VIBE="$NO_VIBE_STUBS:$REAL_BIN_DIR"

GIT_REPO="$TMP_ROOT/repo"
mkdir -p "$GIT_REPO"
git -C "$GIT_REPO" init -q

NOT_GIT_REPO="$TMP_ROOT/not_repo"
mkdir -p "$NOT_GIT_REPO"

PASS=0
FAIL=0

run() {
  # run <PATH> <MISTRAL_API_KEY> <script args...>
  local path_val="$1" key_val="$2"; shift 2
  env -i PATH="$path_val" MISTRAL_API_KEY="$key_val" HOME="$HOME" "$BASH_BIN" "$SCRIPT" "$@" 2>&1
}

check() {
  local desc="$1" exit_code="$2" grep_for="$3" output="$4"
  if [[ "$exit_code" -ne 0 ]] && grep -qi "$grep_for" <<<"$output"; then
    echo "PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $desc (exit=$exit_code)"
    echo "  output: $output"
    FAIL=$((FAIL + 1))
  fi
}

out=$(run "$PATH_FULL" "dummy"); ec=$?
check "no args -> usage error" "$ec" "usage" "$out"

out=$(run "$PATH_FULL" "dummy" 1 2 3); ec=$?
check "too many args -> usage error" "$ec" "usage" "$out"

out=$(run "$PATH_FULL" "dummy" abc "$GIT_REPO"); ec=$?
check "non-numeric issue number -> error" "$ec" "numeric" "$out"

out=$(run "$PATH_NO_GH" "dummy" 42 "$GIT_REPO"); ec=$?
check "missing gh -> clear error" "$ec" "gh" "$out"

out=$(run "$PATH_NO_VIBE" "dummy" 42 "$GIT_REPO"); ec=$?
check "missing vibe -> clear error" "$ec" "vibe" "$out"

out=$(run "$PATH_FULL" "" 42 "$GIT_REPO"); ec=$?
check "missing MISTRAL_API_KEY -> clear error" "$ec" "MISTRAL_API_KEY" "$out"

out=$(run "$PATH_FULL" "dummy" 42 "$TMP_ROOT/does-not-exist"); ec=$?
check "nonexistent repo path -> clear error" "$ec" "does not exist" "$out"

out=$(run "$PATH_FULL" "dummy" 42 "$NOT_GIT_REPO"); ec=$?
check "non-git repo path -> clear error" "$ec" "git repository" "$out"

# --- Closing-behavior tests (stub gh + vibe, no network) ---
#
# Stub gh handles: issue view (returns fake title/body JSON),
# issue comment / issue close (appends to a log file so we can assert calls).
# Stub vibe either makes a commit (success) or does nothing and exits 1 (no commit).

GH_LOG="$TMP_ROOT/gh_calls.log"
: > "$GH_LOG"

CLOSE_STUBS="$TMP_ROOT/close_stubs"
mkdir -p "$CLOSE_STUBS"

cat > "$CLOSE_STUBS/gh" <<'STUB_GH'
#!/usr/bin/env bash
# Stub gh: log every call; answer `issue view` with fake JSON.
echo "gh $*" >> "$GH_LOG"
args=" $* "
case "$args" in
  *" issue view "*)
    case "$args" in
      *" title "*) echo '{"title":"Fake issue title"}' ;;
      *" body "*)  echo '{"body":"Fake issue body"}' ;;
      *)            echo '{}' ;;
    esac
    ;;
  *" issue comment "*|*" issue close "*)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
STUB_GH
chmod +x "$CLOSE_STUBS/gh"

# Success stub: vibe makes a commit so AFTER_SHA != BEFORE_SHA, exits 0.
cat > "$CLOSE_STUBS/vibe_ok" <<'STUB_VIBE_OK'
#!/usr/bin/env bash
# Find the repo path from --workdir and make a commit there.
while [[ $# -gt 0 ]]; do
  case "$1" in
    --workdir) REPO="$2"; shift 2 ;;
    *) shift ;;
  esac
done
git -C "$REPO" -c user.email=stub@test -c user.name=stub commit -q --allow-empty -m "stub commit Closes #42"
echo '{"outcome":"ok"}'
exit 0
STUB_VIBE_OK
chmod +x "$CLOSE_STUBS/vibe_ok"

# Failure stub: vibe does nothing, exits 1 (no commit produced).
cat > "$CLOSE_STUBS/vibe_fail" <<'STUB_VIBE_FAIL'
#!/usr/bin/env bash
echo '{"outcome":"blocked"}'
exit 1
STUB_VIBE_FAIL
chmod +x "$CLOSE_STUBS/vibe_fail"

# Repo with an initial commit so HEAD exists before the run.
CLOSE_REPO="$TMP_ROOT/close_repo"
mkdir -p "$CLOSE_REPO"
git -C "$CLOSE_REPO" init -q
git -C "$CLOSE_REPO" -c user.email=stub@test -c user.name=stub commit -q --allow-empty -m "initial"

PATH_CLOSE_OK="$CLOSE_STUBS:$REAL_BIN_DIR"
# vibe_ok is named differently; symlink it as `vibe` in a dedicated dir.
OK_VIBE_DIR="$TMP_ROOT/ok_vibe"
mkdir -p "$OK_VIBE_DIR"
cp "$CLOSE_STUBS/vibe_ok" "$OK_VIBE_DIR/vibe"
cp "$CLOSE_STUBS/gh" "$OK_VIBE_DIR/gh"
PATH_CLOSE_OK="$OK_VIBE_DIR:$REAL_BIN_DIR"

FAIL_VIBE_DIR="$TMP_ROOT/fail_vibe"
mkdir -p "$FAIL_VIBE_DIR"
cp "$CLOSE_STUBS/vibe_fail" "$FAIL_VIBE_DIR/vibe"
cp "$CLOSE_STUBS/gh" "$FAIL_VIBE_DIR/gh"
PATH_CLOSE_FAIL="$FAIL_VIBE_DIR:$REAL_BIN_DIR"

check_grep() {
  # check_grep <desc> <expected_exit_zero:0|1> <grep_for> <haystack_file>
  local desc="$1" want_zero="$2" grep_for="$3" hay="$4"
  if [[ "$want_zero" == "0" ]]; then
    if grep -q "$grep_for" "$hay"; then
      echo "PASS: $desc"; PASS=$((PASS + 1))
    else
      echo "FAIL: $desc (pattern '$grep_for' not found)"; FAIL=$((FAIL + 1))
    fi
  else
    if grep -q "$grep_for" "$hay"; then
      echo "FAIL: $desc (pattern '$grep_for' unexpectedly found)"; FAIL=$((FAIL + 1))
    else
      echo "PASS: $desc"; PASS=$((PASS + 1))
    fi
  fi
}

# Success path: vibe makes a commit -> script must comment with SHA + close.
: > "$GH_LOG"
out=$(env -i PATH="$PATH_CLOSE_OK" MISTRAL_API_KEY="dummy" HOME="$HOME" GH_LOG="$GH_LOG" \
  "$BASH_BIN" "$SCRIPT" 42 "$CLOSE_REPO" 2>&1); ec=$?
check_grep "success run -> gh issue comment called" 0 "issue comment 42" "$GH_LOG"
check_grep "success run -> comment body contains commit SHA" 0 "commit [0-9a-f]\{7,\}" "$GH_LOG"
check_grep "success run -> gh issue close called" 0 "issue close 42" "$GH_LOG"

# Failure path: vibe exits 1, no commit -> script must NOT close the issue.
: > "$GH_LOG"
out=$(env -i PATH="$PATH_CLOSE_FAIL" MISTRAL_API_KEY="dummy" HOME="$HOME" GH_LOG="$GH_LOG" \
  "$BASH_BIN" "$SCRIPT" 42 "$CLOSE_REPO" 2>&1); ec=$?
check_grep "no-commit run -> gh issue close NOT called" 1 "issue close 42" "$GH_LOG"
check_grep "no-commit run -> gh issue comment NOT called" 1 "issue comment 42" "$GH_LOG"

echo ""
echo "$PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
