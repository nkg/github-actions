#!/usr/bin/env bash
#
# Test the Merge step in .github/workflows/dependabot-auto-merge.yml.
#
# It picks which token merges. Retrying with GITHUB_TOKEN after the wrong kind
# of failure would hide a broken App, and the default branch would silently go
# back to having no CI after a merge.
#
# The step's `run:` block is extracted FROM the workflow and run verbatim
# against a fake `gh`, so this test cannot drift from what runs.
#
# Run from the repo root: ./tests/dependabot-merge.test.sh

set -uo pipefail

WF=".github/workflows/dependabot-auto-merge.yml"
[ -f "$WF" ] || { echo "run from the repo root" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Everything under `id: merge`'s `run: |`; it is the last step in the file.
awk '
  /^ *id: merge$/ { in_step = 1 }
  in_step && /^ *run: \|/ { in_run = 1; next }
  in_run { print }
' "$WF" | sed 's/^          //' > "$work/merge.sh"
grep -q 'gh pr merge' "$work/merge.sh" || { echo "could not extract the merge script" >&2; exit 1; }
bash -n "$work/merge.sh" || { echo "extracted more than the merge script" >&2; exit 1; }

# Fake gh: logs "<token> <args>", and fails with $FAIL_<token> if that is set.
mkdir -p "$work/bin"
cat > "$work/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$GH_TOKEN $*" >> "$CALLS"
var="FAIL_$GH_TOKEN"
[ -n "${!var-}" ] && { echo "${!var}" >&2; exit 1; }
exit 0
GH
chmod +x "$work/bin/gh"

pass=0 fail=0
# check <name> <expected exit> <expected calls> [VAR=value ...]
check() {
  local name="$1" want_rc="$2" want="$3"; shift 3
  : > "$work/calls"
  env -i PATH="$work/bin:/usr/bin:/bin" CALLS="$work/calls" \
    REPO=o/r PR=7 STRATEGY=squash USE_AUTO=false FALLBACK_TOKEN="" "$@" \
    bash "$work/merge.sh" > "$work/log" 2>&1
  local rc=$? got
  got=$(cat "$work/calls")
  if [ "$rc" = "$want_rc" ] && [ "$got" = "$want" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    echo "FAIL: $name: exit $rc (want $want_rc), calls:"
    printf '%s\n' "$got" | sed 's/^/    /'
    sed 's/^/    log: /' "$work/log"
  fi
}

now="pr merge --squash --repo o/r 7"
auto="pr merge --auto --squash --repo o/r 7"
# shellcheck disable=SC2016  # literal backticks, as GitHub writes them
refused='refusing to allow a GitHub App to create or update workflow `.github/workflows/ci.yml` without `workflows` permission'

check "no App: GITHUB_TOKEN merges"        0 "job $now"            GH_TOKEN=job
check "no App: native auto-merge"          0 "job $auto"           GH_TOKEN=job USE_AUTO=true
check "no App: a failure fails, no retry"  1 "job $now"            GH_TOKEN=job FAIL_job="$refused"
check "App merges"                         0 "app $now"            GH_TOKEN=app FALLBACK_TOKEN=job
check "App: native auto-merge"             0 "app $auto"           GH_TOKEN=app FALLBACK_TOKEN=job USE_AUTO=true
check "App refused a workflow edit"        0 "app $now"$'\n'"job $now" GH_TOKEN=app FALLBACK_TOKEN=job FAIL_app="$refused"
check "fallback fails too"                 1 "app $now"$'\n'"job $now" GH_TOKEN=app FALLBACK_TOKEN=job FAIL_app="$refused" FAIL_job=conflict
check "App fails otherwise: no fallback"   1 "app $now"            GH_TOKEN=app FALLBACK_TOKEN=job FAIL_app="Resource not accessible by integration"
check "invalid strategy never merges"      1 ""                    GH_TOKEN=job STRATEGY=yolo

echo "dependabot-merge: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
