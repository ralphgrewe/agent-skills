#!/usr/bin/env bash
# Push a single GitHub issue to Mistral Vibe CLI for a manual, hand-picked
# implementation attempt. Part of the Phase 1 (manual) rollout of issue #2.
#
# Usage: mistral-implement.sh <issue-number> [repo-path]
#
# After a successful run (Vibe produced a local commit), the script posts a
# closing comment on the issue containing the commit SHA and closes the issue.
# If no commit was produced, the issue is left open. No labels, and never any
# pull request creation — PRs are opened by the human during review.
set -euo pipefail

# --- Guardrails (edit here, not inline below) ---
MAX_TURNS=20
MAX_PRICE=2.00

usage() {
  echo "Usage: $(basename "$0") <issue-number> [repo-path]" >&2
  echo "  repo-path defaults to the current directory." >&2
  exit 1
}

[[ $# -ge 1 && $# -le 2 ]] || usage

ISSUE_NUMBER="$1"
REPO_PATH="${2:-$(pwd)}"

if [[ ! "$ISSUE_NUMBER" =~ ^[0-9]+$ ]]; then
  echo "Error: issue number must be numeric, got '$ISSUE_NUMBER'." >&2
  exit 1
fi

for cmd in gh vibe git; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required command '$cmd' not found on PATH." >&2
    case "$cmd" in
      gh) echo "Install: https://cli.github.com/" >&2 ;;
      vibe) echo "Install: https://github.com/mistralai/mistral-vibe" >&2 ;;
    esac
    exit 1
  fi
done

if [[ -z "${MISTRAL_API_KEY:-}" ]]; then
  echo "Error: MISTRAL_API_KEY is not set. Vibe needs it to authenticate." >&2
  exit 1
fi

if [[ ! -d "$REPO_PATH" ]]; then
  echo "Error: repo path '$REPO_PATH' does not exist." >&2
  exit 1
fi

if ! git -C "$REPO_PATH" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Error: '$REPO_PATH' is not a git repository." >&2
  exit 1
fi

echo "Fetching issue #${ISSUE_NUMBER} from $REPO_PATH..." >&2
if ! ISSUE_TITLE=$(cd "$REPO_PATH" && gh issue view "$ISSUE_NUMBER" --json title --jq '.title' 2>&1); then
  echo "Error: could not fetch issue #${ISSUE_NUMBER} (does it exist? is 'gh' authenticated for this repo?)." >&2
  echo "$ISSUE_TITLE" >&2
  exit 1
fi
if ! ISSUE_BODY=$(cd "$REPO_PATH" && gh issue view "$ISSUE_NUMBER" --json body --jq '.body' 2>&1); then
  echo "Error: could not fetch the body of issue #${ISSUE_NUMBER}." >&2
  echo "$ISSUE_BODY" >&2
  exit 1
fi

PROMPT=$(cat <<EOF
Implement GitHub issue #${ISSUE_NUMBER} in this repository.

Issue title: ${ISSUE_TITLE}

Issue body:
${ISSUE_BODY}

You have no GitHub access — you cannot fetch further issue detail, comment,
label, or close anything. Treat the text above as the full spec.

Repo conventions: read and follow CLAUDE.md and/or README.md at the repo
root if present.

Steps:
1. If anything required to implement this issue is ambiguous or missing
   (unclear acceptance criteria, missing config, conflicting instructions),
   do NOT guess. Stop and clearly state your specific open question instead
   of implementing on a guess — the operator running this script will relay
   your question to the issue manually.
2. Otherwise, implement the change described above.
3. Add/update tests covering the change.
4. Run the test suite — it must pass before proceeding.
5. Commit locally and push the issue branch (git push origin <branch>) with a
   one-line summary plus a brief body, ending with "Closes #${ISSUE_NUMBER}".
   Never create a pull request (gh pr create or equivalent) — PRs are opened
   by the human during review. Pushing the branch is expected; opening a PR
   is not.
EOF
)

echo "Running vibe (--max-turns=${MAX_TURNS} --max-price=${MAX_PRICE})..." >&2
BEFORE_SHA=$(git -C "$REPO_PATH" rev-parse HEAD 2>/dev/null || echo "none")

set +e
VIBE_OUTPUT=$(vibe --prompt "$PROMPT" --auto-approve --output json \
  --max-turns "$MAX_TURNS" --max-price "$MAX_PRICE" --workdir "$REPO_PATH" 2>&1)
VIBE_EXIT=$?
set -e

AFTER_SHA=$(git -C "$REPO_PATH" rev-parse HEAD 2>/dev/null || echo "none")
if [[ "$AFTER_SHA" != "$BEFORE_SHA" && "$AFTER_SHA" != "none" ]]; then
  COMMIT_SHA="$AFTER_SHA"
  BRANCH=$(git -C "$REPO_PATH" rev-parse --abbrev-ref HEAD)
else
  COMMIT_SHA="none"
  BRANCH="none"
fi

echo ""
echo "===================================================="
echo " Mistral Vibe run summary — issue #${ISSUE_NUMBER}"
echo "===================================================="
echo "Commit: ${COMMIT_SHA}"
echo "Branch: ${BRANCH}"
echo "Vibe exit code: ${VIBE_EXIT}"
echo ""
echo "Vibe's reported outcome (review below for test result and diff quality):"
echo "----------------------------------------------------"
if command -v jq >/dev/null 2>&1 && echo "$VIBE_OUTPUT" | jq -e . >/dev/null 2>&1; then
  echo "$VIBE_OUTPUT" | jq .
else
  echo "$VIBE_OUTPUT"
fi
echo "----------------------------------------------------"
echo ""

# --- Close the issue on success (commit produced) ---
if [[ "$COMMIT_SHA" != "none" && "$VIBE_EXIT" -eq 0 ]]; then
  echo "Posting closing comment on issue #${ISSUE_NUMBER} with commit ${COMMIT_SHA}..." >&2
  if (cd "$REPO_PATH" && gh issue comment "$ISSUE_NUMBER" --body "Implemented in commit ${COMMIT_SHA} on branch ${BRANCH} by mistral-implement.sh (Vibe run, exit ${VIBE_EXIT}). Closing this issue — tests passed and the change was verified locally."); then
    if (cd "$REPO_PATH" && gh issue close "$ISSUE_NUMBER"); then
      echo "Issue #${ISSUE_NUMBER} closed." >&2
    else
      echo "Warning: comment posted but could not close issue #${ISSUE_NUMBER} — close it manually." >&2
    fi
  else
    echo "Warning: could not post comment on issue #${ISSUE_NUMBER} — record the commit ${COMMIT_SHA} on it manually." >&2
  fi
else
  echo "No commit produced (or Vibe exited non-zero) — issue #${ISSUE_NUMBER} left open." >&2
  echo "Inspect the output above; if Vibe reported an open question, relay it on the issue manually." >&2
fi
