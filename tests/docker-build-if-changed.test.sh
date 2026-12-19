#!/usr/bin/env bash
#
# Test the "Decide whether to build" step in .github/workflows/docker-build.yml.
#
# A wrong "skip" means merged code silently never ships, so these cases lean
# on the situations where skipping would be wrong.
#
# The step's `run:` block is extracted FROM the workflow and run verbatim
# against a real git repo and a fake `docker`, so this test cannot drift from
# what runs.
#
# Run from the repo root: ./tests/docker-build-if-changed.test.sh

set -uo pipefail

WF=".github/workflows/docker-build.yml"
[ -f "$WF" ] || { echo "run from the repo root" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

awk '
  /id: decide/ { in_step = 1 }
  in_step && /^ *run: \|/ { in_run = 1; next }
  in_run {
    print
    if ($0 ~ /echo "build=\$build"/) exit
  }
' "$WF" | sed 's/^          //' > "$work/decide.sh"
# shellcheck disable=SC2016  # a literal $build, as written in the workflow
grep -q 'build=\$build' "$work/decide.sh" || { echo "could not extract the script" >&2; exit 1; }

# Fake docker: LATEST is the revision label of :latest, SHAPE the form buildx
# reports it in. With LATEST empty the image doesn't exist.
mkdir -p "$work/bin"
cat > "$work/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
[ "$4" = "ghcr.io/org/app:latest" ] || { echo "unexpected image: $4" >&2; exit 1; }
[ -n "${LATEST:-}" ] || { echo "ERROR: $4: not found" >&2; exit 1; }
img="{\"config\":{\"Labels\":{\"org.opencontainers.image.revision\":\"$LATEST\"}}}"
case "${SHAPE:-single}" in
  single) echo "$img" ;;
  multi) echo "{\"linux/amd64\":$img,\"linux/arm64\":$img}" ;;
  unlabelled) echo '{"config":{}}' ;;
esac
DOCKER
chmod +x "$work/bin/docker"

repo="$work/repo"
g() { git -C "$repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
commit() { # <file>: change it, commit, print the sha
  mkdir -p "$repo/$(dirname "$1")"
  echo x >> "$repo/$1"
  g add -A && g commit -qm "$1" && g rev-parse HEAD
}
git init -q -b main "$repo"
app=$(commit src/main.go)
code=$(commit src/other.go)
docs=$(commit README.md)
ci=$(commit .github/workflows/ci.yml)
g checkout -q -b pr-app "$docs" && commit src/new.go > /dev/null
g checkout -q -b merge-app "$ci" && g merge -q --no-ff -m merge pr-app
g checkout -q -b pr-lock "$docs" && commit go.sum > /dev/null
g checkout -q -b merge-lock "$ci" && g merge -q --no-ff -m merge pr-lock

paths=$'.\n  :(exclude,glob)**/*.md\n\n:(exclude).github\n'
pass=0 fail=0
# check <name> <expected build> <checkout> [VAR=value ...]
check() {
  local name="$1" want="$2" at="$3"; shift 3
  g checkout -q --detach "$at"
  : > "$work/out"
  (cd "$repo" && env PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" \
    PATHS="$paths" PR_PATHS="" IMAGE=ghcr.io/Org/App EVENT=push \
    REF=refs/heads/main DEFAULT_REF=refs/heads/main ATTEMPT=1 "$@" \
    bash "$work/decide.sh") > "$work/log" 2>&1
  local got
  got=$(sed -n 's/^build=//p' "$work/out")
  if [ "$got" = "$want" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    echo "FAIL: $name: build=${got:-<unset>}, want ${want:-<unset>}"
    sed 's/^/    /' "$work/log"
  fi
}

# Default branch
check "only excluded files changed"        false "$ci"   LATEST="$code"
check "nothing changed"                    false "$ci"   LATEST="$ci"
check "code changed"                       true  "$code" LATEST="$app"
check "earlier code never shipped"         true  "$ci"   LATEST="$app"
check "multi-platform image, skip"         false "$ci"   LATEST="$code" SHAPE=multi
check "multi-platform image, build"        true  "$ci"   LATEST="$app" SHAPE=multi
check "repository_dispatch, skip"          false "$ci"   LATEST="$code" EVENT=repository_dispatch
check "no image yet"                       true  "$ci"
check "image without a revision label"     true  "$ci"   LATEST="$code" SHAPE=unlabelled
check "revision not in history"            true  "$ci"   LATEST=1111111111111111111111111111111111111111
check "re-run after a failed sign"         true  "$ci"   LATEST="$ci" ATTEMPT=2
check "manual run"                         true  "$ci"   LATEST="$ci" EVENT=workflow_dispatch
check "tag"                                true  "$ci"   LATEST="$ci" REF=refs/tags/v1.0.0
check "another branch"                     true  "$ci"   LATEST="$ci" REF=refs/heads/next
check "blank paths"                        true  "$ci"   LATEST="$ci" PATHS=$'\n \n'
check "bad pathspec leaves it unset"       ""    "$ci"   LATEST="$ci" PATHS=":(nonsense)x"

# Pull requests (HEAD is the merge commit, its first parent the base)
pr=(EVENT=pull_request REF=refs/pull/1/merge)
check "PR changes code"                    true  merge-app  "${pr[@]}"
check "PR changes code, recipe-only paths" false merge-app  "${pr[@]}" PR_PATHS=$'Dockerfile\ngo.sum'
check "PR changes lockfile, recipe-only"   true  merge-lock "${pr[@]}" PR_PATHS=$'Dockerfile\ngo.sum'
check "PR changes only CI files"           false "$ci"      "${pr[@]}"
check "PR with no parent to compare"       true  "$app"     "${pr[@]}"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
