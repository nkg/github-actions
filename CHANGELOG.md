# Changelog

All notable changes documented here. Format roughly follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the
project uses [SemVer](https://semver.org/) for the `vMAJOR.MINOR.PATCH` tags.

## [Unreleased]

### Added

- **`docker-build.yml` can skip the build when nothing in the image changed**
  (`build-if-changed`, plus `pr-build-if-changed` for a narrower list on pull
  requests). Callers rebuilt and re-tagged `latest` on every merge, including
  ones that only bumped a workflow. On the default branch the comparison is
  with the commit `:latest` was built from (its
  `org.opencontainers.image.revision` label), not the previous push, so
  changes from a failed or superseded run still ship. Anything it can't
  decide builds. A trigger's own `paths:` can't do this: it would skip the
  tests as well. With the inputs empty nothing changes, beyond a skipped
  `changes` job in the run. Tested by `tests/docker-build-if-changed.test.sh`.
- **`dependabot-auto-merge.yml` can merge as a GitHub App**
  (`merge-app-client-id`, with the `MERGE_APP_PRIVATE_KEY` secret). GitHub
  starts no `push` workflows for a merge made with `GITHUB_TOKEN`, so after
  an auto-merge nothing tested, built or published the default branch until
  the next human merge. An App's merge is an ordinary push. The token is
  limited to the calling repo, with contents and pull-requests only; if
  GitHub refuses a PR that edits workflow files for lack of `workflows`, that
  PR is merged with `GITHUB_TOKEN` as before, with a warning. With the input
  empty nothing changes. Tested by `tests/dependabot-merge.test.sh`.
- **`container-security.yml` can report without failing** (`fail-on-findings`,
  default `true`, so nothing changes for current callers). Most findings in
  third-party images are OS packages or Go runtimes the publisher has not
  rebuilt yet. Even their newest tags fail. sproncy-distillery had failed
  every weekly run since November on images it cannot patch. With `false` the
  scan still runs, the scan step still shows its table, and each image with
  findings gets a warning annotation, but the job passes. Covered by a new
  `integration-container-security-report-only` self-test job.

## [3.8.0] - 2026-11-19

### Added

- **`dependabot-auto-merge.yml` can gate the `workflow_run` path on every
  workflow that must pass** (`required-workflows`, plus `optional-workflows`
  for path-filtered ones). A `workflow_run` trigger fires once per workflow,
  so the first one to go green merged the PR while the rest were still
  running; and callers still on the default `pull_request` + `--auto` path
  merged at once on private Free-plan repos, which have no required checks
  for `--auto` to wait for (sproncy-website-scrapers #646 merged 11 s after
  its CI started, with tests failing). The gate checks each listed workflow's
  run for the PR's head commit and fails closed: a missing required run, a
  running, failed, cancelled or skipped one, or an API error blocks; an
  optional one may be absent or skipped. It is a separate job that declares
  no permissions, so only callers that use it grant `actions: read`; with
  the inputs empty nothing changes. Replaces the inline gate job eleven
  callers copied. Tested by `tests/dependabot-gate.test.sh`, which runs the
  gate script verbatim against a fake `gh`. (#94)

## [3.7.0] - 2026-10-19

### Changed

- **Public repos always get GitHub-hosted runners from `secret-scan.yml`,
  `lint-workflows.yml`, `dependabot-auto-merge.yml` and
  `claude-code-review.yml`.** Each job's `runs-on` now overrides the input
  with `["ubuntu-latest"]` (`["ubuntu-24.04"]` for the review) whenever
  `github.event.repository.visibility` is `public`. The comments added in
  3.6.0 said no public repo consumes these, which was wrong: six `nkg/*`
  public repos call `secret-scan` or `lint-workflows`. The ones that left
  `runs-on` unset (`lint-workflows` in `nkg/gha-token-server` and
  `nkg/distrobuilder-proxmox-lxc-images`), or had no self-hosted runner
  registered (`nkg/gha-nomad-dispatcher`), queued for 24h and were cancelled
  on every run. Self-hosted would also have run fork PRs on our own hosts.
  Private callers are unchanged. An event with no `repository` in its payload
  falls back to the input, so public callers should keep passing a hosted
  `runs-on`. (#93)

### Fixed

- **`docker-build.yml` no longer tags an image before Trivy has scanned it.**
  The build pushed with its tags (including `latest`) and only then ran the
  failing scan, so a red gate still left the rejected image live: on
  `HordiaLabs/extractor-llm` an image with two HIGH findings carried `latest`
  and `main` for a day. The build now pushes by digest with no tags, the scan
  runs against that digest, and a new "Tag the scanned digest" step applies
  the tags with `docker buildx imagetools create` only if it passes. Cosign
  moves below the scan too, so a signature is only issued for an image that
  passed. Multi-arch safe; no input or output changes. The untagged digest of
  a failed build stays in the registry until GC but nothing resolves to it.
  Callers that pass `run-trivy-scan: false` see the same tags as before, one
  step later. (#87)

## [3.6.0] - 2026-09-21

### Changed

- **`claude-code-review.yml` defaults `runs-on` to the self-hosted pool**
  (`'["self-hosted", "linux", "x64"]'`), matching `claude.yml`. Actions
  credits are exhausted across HordiaLabs, Sproncy and Regularmusic, so a
  GitHub-hosted job never starts — it fails ~2s after queueing with *"recent
  account payments have failed or your spending limit needs to be
  increased"* — and because every other job in those repos already runs
  self-hosted, that read as one flaky reviewer rather than a billing stop.
  41 private repos took the hosted default. The reasons hosted was chosen in
  3.4.0 still hold and stay in the file comment; revisit when credits reset.
  Public consumers (fork PRs on a shared pool) must pass `'["ubuntu-24.04"]'`.
  (#88)

- **`secret-scan.yml`, `dependabot-auto-merge.yml` and `lint-workflows.yml`
  default `runs-on` to the self-hosted pool** for the same reason. An audit
  of 201 reusable-workflow calls found 11 non-review calls still landing on
  hosted runners, all `@v3` stubs that omitted `runs-on`, so flipping the
  default fixes them on the next floating-tag move with no per-repo edits.
  (#89)

### Fixed

- `trivy-repo.yml` — install Trivy in an explicit, verified step instead of
  letting `trivy-action` do it inline, and pass `skip-setup-trivy: true`.

  `trivy-action` installs Trivy and immediately scans, so a setup that
  half-works surfaces as `trivy: command not found` (exit 127) from the scan,
  naming neither the cause nor the step responsible. Hit on a self-hosted
  runner where `actions/cache` restored the binary to
  `/home/runner/.local/bin/trivy-bin`, logged *"Cache restored successfully"*,
  ran the `$GITHUB_PATH` step — and the binary still was not there. That host
  had a doubled `/home/runner/runner/_work` layout while its sibling in the
  same run had `/home/runner/_work`; the pool is not uniform and the cached
  path derives from that layout.

  The new step sets `cache: false`, trading a ~45MB download per run for a
  restore path that cannot silently no-op, and `trivy --version` then fails at
  setup, loudly, rather than as a mystery 127 mid-scan. Applied to both the
  table-scan and SARIF jobs, which shared the failure mode.

### Added

- `trivy-repo.yml` — `trivy-version` input (string, default `v0.70.0`),
  pinning the Trivy binary the new setup step installs so a scan cannot start
  reporting differently because upstream moved.

### Fixed

- **`auto-revert-on-main-failure.yml` no longer fails outright when the bad
  commit touched a workflow file.** It pushes with `GITHUB_TOKEN`, which GitHub
  categorically forbids from creating or updating anything under
  `.github/workflows/` — `workflows` is not among the grantable `permissions:`
  scopes, so this was never a misconfiguration that could be corrected. The
  push was rejected *after* the revert commit was made, and the job died with
  `refusing to allow a GitHub App to create or update workflow ... without
  'workflows' permission`: a red check that reads like a setup error and buries
  the CI failure it was reacting to. The job now detects that case before
  committing and **opens an issue** instead, so the regression is still
  surfaced. Callers need `issues: write` for that path (the example stub is
  updated).

  Two latent bugs found while fixing it: the path check has to diff against the
  first parent, because `git diff-tree -r <sha>` lists nothing for a merge
  commit and the bad SHA usually *is* a merge; and auto-revert has therefore
  never once succeeded against a workflow-file regression.

### Added

- **`auto-revert-on-main-failure.yml` gained `revert-app-client-id` and a
  `REVERT_APP_PRIVATE_KEY` secret**, both optional. When supplied, the revert
  branch is pushed with a scoped App installation token carrying
  `permission-workflows: write`, so workflow-file commits are reverted
  automatically rather than raising an issue. Use a dedicated App: a credential
  that can rewrite workflow files can rewrite CI itself.

## [3.5.0] - 2026-09-18

### Added

- **`docker-build.yml` gained an `upload-sarif` input** (boolean, default
  `true`, mirroring the input of the same name on `trivy-repo.yml`). Uploading
  a SARIF report to code scanning requires GitHub Advanced Security, which
  private repos on the Free plan do not have, so the `Upload SARIF` step failed
  with `Advanced Security must be enabled for this repository to use code
  scanning` on every push to `main` while the Trivy scan immediately above it
  passed. That is a permanently red check reporting an entitlement rather than
  a security finding. Consumers on the Free plan pass `upload-sarif: false`;
  the SARIF generation step is gated on the same input, so nothing is produced
  that cannot be uploaded. Default is `true`, so existing behaviour is
  unchanged for anyone who has Advanced Security.

### Fixed

- **`docker-build.yml` no longer runs `docker/setup-qemu-action` for
  single-architecture builds.** QEMU exists only to emulate a foreign
  architecture; the runners are all X64 and `platforms` defaults to
  `linux/amd64`, so for most consumers the step installed binfmt handlers that
  nothing subsequently used. It is not free: **16m18s** on one observed
  `extractor-llm` run, ahead of a build that never needed it, on a three-runner
  pool where queueing is the dominant cost. The step is now skipped when
  `platforms` is exactly `linux/amd64`. The two consumers that genuinely
  cross-build — `scraper-proxy-router` (always) and `store-s3` (on `main`) —
  request `linux/arm64` and still get QEMU.

## [3.4.0] - 2026-09-11

### Changed

- **`claude-code-review.yml` now defaults to a GitHub-hosted runner**
  (`["ubuntu-24.04"]`) instead of `["self-hosted", "linux", "x64"]`. The job
  reads a PR diff and calls the Claude API — it needs no private-network
  access, no local toolchain and no persistent state, so a self-hosted runner
  bought it nothing while costing a great deal on a contended pool: measured
  queue times of 40–77 minutes for 3–6 minutes of work, reviews routinely
  landing after the PR had already merged, and outright failure at runner
  assignment in roughly one run in six. Both faults are queueing artefacts
  rather than review problems.

  **This changes behaviour for every consumer that does not pass `runs-on`
  explicitly** — currently all but one. Consumers that want the old behaviour
  pass `runs-on: '["self-hosted", "linux", "x64"]'`, which is what
  `sproncy/monitoring_stack` already does and is therefore unaffected.

  Hosted minutes are metered on private repos; a review is 3–6 minutes, so
  budget accordingly. The image is pinned to a dated label rather than
  `ubuntu-latest` so a GitHub-side bump is an intentional, reviewable change.

## [3.3.0] - 2026-09-10

### Added

- `go.yml` inputs `go-cache` (default `true`) and `postgres-ready-timeout`
  (default `60`). Both defaults preserve existing behaviour; see the Fixed
  entries below for why they exist.

### Fixed

- `docker-build.yml` no longer fails the Trivy image scan and SBOM step for
  orgs whose name contains uppercase letters. The digest-based refs were
  assembled by hand from the raw `image-name` input — normally
  `github.repository`, which preserves casing — while `docker/metadata-action`
  lowercases internally for the push tags. Trivy rejected the result with
  `could not parse reference: ghcr.io/HordiaLabs/store-postgres@sha256:...`,
  so every push to the default branch failed at the scan step even though the
  image had built and pushed cleanly. A new `Resolve image ref` step
  lowercases registry + name once, and the three digest refs use it.
  Lowercasing uses `tr` rather than bash 4's `${VAR,,}`, since this reusable
  also runs on self-hosted macOS runners, where bash is still 3.2.

- `go.yml` gained `go-cache` (default `true`, unchanged behaviour). Setting it
  `false` skips `actions/setup-go`'s module/build cache on runners where the
  post-job save is unreliable: on a containerized self-hosted runner the `tar`
  that packs a cold cgo-heavy build cache has been seen to wedge, still
  running 28 minutes later and consuming the job's entire 30-minute timeout in
  the `Post Set up Go` step, after every real step had passed.

- `go.yml` now pulls the Postgres image before starting the readiness clock,
  and the wait is configurable via `postgres-ready-timeout` (default `60`,
  unchanged). A cold pull on a slow runner used to consume most of the 60s
  budget, so the wait expired on container init that had barely started —
  reported as `postgres did not become ready in 60s` while the container log
  showed the server coming up right at the boundary.

- Renovate's `customManager` now matches every `# renovate:` annotation in
  the repo (8 of 8, previously 5). The regex anchored `default:` to the line
  *immediately* after the comment, so three inputs that carried a `type:`
  line in between — `actionlint-version`, `betterleaks-version` and
  `taplo-version` — were silently skipped. Those pins would never have been
  offered an update, and a dashboard with nothing on it looks identical to
  one where everything is current.

  Two changes, belt and braces: the three annotations moved to sit directly
  above their `default:`, matching the convention the other five already
  followed; and the regex now tolerates intervening `type:`/`required:`
  lines so the next input added does not reintroduce the problem. The skip
  list stops at those two keys deliberately — both are always single-line
  scalars, whereas `description:` is often a `|` block, and skipping it
  would let an annotation bind across arbitrary text to an unrelated
  `default:` further down the file.

- Added `.betterleaks.toml` so this repo's own secret scan runs clean.
  `tests/plaintext-scan.test.sh` is a corpus of deliberately secret-shaped
  fixtures — half of them true-positives by design, feeding the sops-audit
  plaintext scanner — so the default rules flagged three of them on every
  full-history scan. That blocked the `pre-push` betterleaks hook for
  everyone, from a clean tree, on a branch that had touched nothing related.

  The allowlist is scoped to that single path rather than `tests/**`, and
  `[extend] useDefault = true` keeps the full 417-rule default set. Both
  matter: a config file without `extend` *replaces* the built-in rules
  instead of adding to them, which would disarm the scan while continuing
  to report success — the same fail-quiet direction the sops-audit
  allowlist guards against.

## [3.2.1] - 2026-09-01

### Fixed

- `sops-audit.yml` — the plaintext-secret scan no longer flags values that
  cannot be secrets. Two classes are now allowlisted:

  - **Indirection** — the value names a secret rather than being one:
    Jinja/Go templates (`{{ ... }}`), shell and env expansion (`${VAR}`,
    `$VAR`), Ansible vault refs (`!vault`), `lookup(...)`, and SOPS
    ciphertext (`ENC[`).
  - **Config enums** — a closed set of literals that are settings, not
    credentials: `on_create`, `always`, `never`, `true`/`false`,
    `enabled`/`disabled`, `latest`, `default` and friends.

  The scan keys off the *name* on the left of the `:`/`=`, so ordinary
  configuration tripped it — `update_password: on_create` is the documented
  API of `ansible.builtin.user`, and `on_create` clears the 8-character
  floor. Consumers could not reword the task, and their only lever was
  excluding the whole file from scanning, disarming real detection to
  silence one line. See [#74](https://github.com/nkg/github-actions/issues/74).

  Deliberately still flagged: `changeme`, `placeholder`, `secret`,
  `password` and friends — plausible real bad values. The allowlist only
  ever suppresses; it never widens what counts as a secret.

- `sops-audit.yml` — SOPS-encrypted **TOML** files are now skipped like every
  other encrypted file. The skip test matched `sops:`, `sops_` and `"sops"`
  but not TOML's `[sops]` metadata block, so an encrypted `.toml` was scanned
  against its own ciphertext.

- `sops-audit.yml` — the reported lines are now taken from the same filtered
  list that decides pass/fail, so what the annotation shows is exactly what
  failed the build.

### Added

- `tests/plaintext-scan.test.sh` plus a `plaintext-scan` job in `self-test.yml`.
  The allowlist can only make the scan *less* sensitive — the direction that
  fails silently — and it reaches every consumer through the floating major
  tag. Half the fixtures are real secrets that must still be caught, so
  widening the allowlist carelessly turns self-test red instead of quietly
  turning detection off.

## [3.2.0] - 2026-08-30

### Added

- `opentofu.yml` — `init-backend` input (boolean, default `true`). Set it to
  `false` to run `tofu init -backend=false`, initialising providers and
  modules without touching the backend.

  Needed by any consumer whose configuration has a `backend` block requiring
  credentials that a lint-only job has no business holding. A bare
  `tofu init` against an S3/R2 backend fails with *"No valid credential
  sources found"* before `validate` ever runs, so a fmt/validate job that was
  green with local state goes red the moment a backend block lands. That is
  exactly what `hordialabs/platform` hit moving its state to Cloudflare R2.

  ```yaml
  uses: nkg/github-actions/.github/workflows/opentofu.yml@v3
  with:
    run-plan: false
    init-backend: false   # fmt + validate only; no state credentials in CI
  ```

  Mutually exclusive with `run-plan`, which needs state — setting both now
  fails fast with an explicit error rather than a confusing one from `plan`.
  Default `true` keeps every existing caller byte-identical.

## [3.1.0] - 2026-08-30

### Changed

- Refreshed every pinned upstream action to its latest release. SHAs and the
  trailing version comments both move; no input surface changes.

  | Action | Was | Now |
  | --- | --- | --- |
  | `astral-sh/setup-uv` | v8.2.0 | v10.0.1 |
  | `actions/checkout` | v6.0.3 | v7.0.1 |
  | `actions/cache` | v5.0.5 | v6.1.0 |
  | `actions/setup-node` | v6.4.0 | v7.0.0 |
  | `actions/setup-go` | v6.4.0 | v7.0.0 |
  | `github/codeql-action/upload-sarif` | v4.36.2 | v4.37.9 |
  | `anthropics/claude-code-action` | v1.0.146 | v1.0.210 |
  | `docker/login-action` | v4.2.0 | v4.6.0 |
  | `docker/setup-buildx-action` | v4.1.0 | v4.3.0 |
  | `docker/setup-qemu-action` | v4.1.0 | v4.2.0 |
  | `docker/metadata-action` | v6.1.0 | v6.2.0 |
  | `docker/build-push-action` | v7.2.0 | v7.3.0 |
  | `erlef/setup-beam` | v1.24.0 | v1.24.1 |
  | `anchore/sbom-action` | v0.24.0 | v0.24.2 |
  | `opentofu/setup-opentofu` | v2.0.1 | v2.0.2 |

  The `actions/*` majors are ESM/dependency migrations with no input changes;
  all were already `node24`, so they need no newer runner agent than the
  pinned versions did. `actions/checkout` v7 additionally refuses to check out
  a fork PR head under `pull_request_target` / `workflow_run` — no workflow
  here does that (the only `ref:` uses are `inputs.default-branch` and
  `github.head_ref`), but consumers that check out a fork head from those
  events will need `actions/checkout@v6` or a redesign.

  `setup-uv` crosses two breaking releases: v9 flips `prune-cache` to `false`
  (larger caches, evicted by GitHub's per-repo LRU — no billing impact), and
  v10 disables caching under `pull_request_target` / `workflow_run` /
  `release` when `enable-cache` is left at `auto`. Every caching call site
  here sets `enable-cache: true` explicitly, so v10's default change is inert
  for them.

- Bumped the pinned tool-version input defaults to current releases; each
  download URL was preflighted against the upstream release assets.

  | Input | Was | Now |
  | --- | --- | --- |
  | `setup-trivy` `trivy-version` | 0.71.0 | 0.74.0 |
  | `setup-cosign` `cosign-version` | v3.1.1 | v3.1.3 |
  | `setup-sops` `sops-version` | v3.13.1 | v3.13.3 |
  | `setup-sops` `age-version` | v1.3.1 | v1.3.2 |
  | `opentofu.yml` `tofu-version` | 1.12.1 | 1.12.6 |

  Already current: `taplo` 0.10.0, `betterleaks` 1.8.1, `actionlint` 1.7.12,
  `trivy-action-version` 0.36.0.

### Documentation

- Example snippets in `README.md` / `examples/README.md` now show
  `actions/checkout@v7`, `astral-sh/setup-uv@v10` and `actions/labeler@v7`
  (the labeler config format is unchanged from v5).

## [3.0.1] - 2026-08-30

### Fixed

- The reusable workflows referenced their own composite actions at `@v2`
  (`setup-mise`, `setup-token`, `setup-deps-reader` — 12 call sites); they now
  reference `@v3`.

  This was self-healing while the repo had one major line: `v2` moved with
  every release, so "the `@v2` composites" were always the current ones. The
  3.0.0 bump froze `v2` at 2.17.0, which would have left every v3 reusable
  pulling composites from that frozen tree forever — inert today, since the
  composites are byte-identical across the bump, but any later composite fix
  on the v3 line would silently never reach v3 consumers.

  Not fixable in the 3.0.0 commit itself: GitHub resolves every `uses:` in a
  job during "prepare actions", `if:`-gated steps included, so a commit
  referencing `@v3` fails CI until the `v3` tag exists. Hence the follow-up
  release.

## [3.0.0] - 2026-08-30

### Changed

- **BREAKING (consumers): `secret-scan.yml` now scans with
  [betterleaks](https://github.com/betterleaks/betterleaks) instead of
  gitleaks, and the `gitleaks-version` input is replaced by
  `betterleaks-version`** (default `1.8.1`). A caller still passing
  `gitleaks-version` will fail validation — drop it, or rename it.

  betterleaks is gitleaks' successor, written from scratch by gitleaks'
  original author after he lost admin control of that repository and its
  name. It is MIT, he retains ownership, and it carries no license key
  requirement for org use — the same reason this workflow installed the OSS
  gitleaks binary rather than the paid official action.

  Compatibility is close to total, which is what made the swap cheap: the
  flags this workflow uses (`--no-banner`, `--redact`,
  `--report-format=sarif`, `--report-path`, `--config`, `--exit-code`,
  `--log-opts`) all exist, release tarballs are named identically in shape,
  and betterleaks still reads `.gitleaks.toml`, `GITLEAKS_CONFIG`,
  `.gitleaksignore` (same fingerprint format) and `gitleaks:allow` comments as
  fallbacks. An existing gitleaks config needs no changes.

  **Expect new findings.** betterleaks reports ~98.6% recall against CredData
  where gitleaks reports ~70.4%, so a repo that scanned clean may not any
  more. This repo was exactly that case: a full-history scan went from *no
  leaks* under gitleaks to *1 leak* under betterleaks — a `generic-password`
  match, at low confidence, on the `GRAFANA_ADMIN_PASSWORD=ci-validate`
  documentation placeholder in `examples/README.md`. Because such matches live
  in committed history, a `betterleaks:allow` comment on the current line
  cannot clear them; the fingerprint has to be pinned (see Added). PR-diff
  mode is unaffected unless the offending line is touched, so the surprise
  lands on push/scheduled full-history runs.

- Other reusables are unchanged. The major bump is repo-wide because the tags
  are: `@v3` now tracks this line, and the docs are updated to match.

### Added

- `secret-scan.yml` — `confidence` input (`low` / `medium` / `high`, default
  empty = report everything). Filters findings below the given confidence,
  which is the blunt escape hatch for the recall increase above when pinning
  individual fingerprints isn't practical.

- `.gitleaksignore` — pins the one low-confidence false positive in this
  repo's own history so the full-history scan and the `pre-push` hook stay
  green. Documents the fingerprint format for consumers hitting the same
  thing.

### Migration

Callers that never set `gitleaks-version` only need the tag bump:

```yaml
uses: nkg/github-actions/.github/workflows/secret-scan.yml@v3
```

Callers that pinned a version rename the input:

```yaml
with:
  betterleaks-version: "1.8.1"   # was: gitleaks-version: "8.30.1"
```

If the first run surfaces false positives, either pin fingerprints in
`.gitleaksignore` (preferred — keeps low-confidence detection on) or set
`confidence: medium`. The SARIF artifact is now named `betterleaks-sarif`.

Local tooling moved too: `mise.toml` pins `betterleaks` and `lefthook.yml`'s
pre-commit/pre-push secret scans invoke it, so `mise install` on an existing
clone swaps the binary.

## [2.17.0] - 2026-08-25

### Added

- `elixir.yml` — `run-prod-compile`, which additionally compiles with
  `MIX_ENV=prod`.

  A Mix release evaluates `config/config.exs` at *build* time under
  `config_env() == :prod`, a path the normal dev/test compile never touches.
  So a missing `config/prod.exs`, a broken `import_config`, or code that only
  compiles under dev/test passes CI green and then fails when the image is
  built.

  Found in a consumer repo where the image build had **never** succeeded —
  every merge to `main` for months failed with
  `could not read file "/app/config/prod.exs"`, while every PR was green. The
  image build was gated `if: github.ref == 'refs/heads/main'` (a reasonable
  pattern, keeping PR-controlled Dockerfiles off self-hosted runners), so the
  failure always landed post-merge on a diff that had already passed review,
  at the end of the run behind `needs:`. Nothing was watching the one place it
  showed up.

  This check moves that class of failure to PR time for a fraction of the cost
  of a full image build. Deliberately not `--warnings-as-errors` — the
  question is whether the production build *works*, not warning hygiene, and a
  prod-only warning in a dependency shouldn't red-line a consumer. `_build` is
  already cached, so the extra prod tree costs a full compile only when the
  lockfile changes.

  Off by default, like the other opt-in gates. Worth enabling for anything
  that ships a release.

## [2.16.0] - 2026-08-24

### Added

- `elixir.yml` — `run-hex-advisory-check` (+ `hex-advisory-ignore`), a
  dependency-advisory gate that reads Hex's own resolver output instead of
  `mix_audit`'s mirror.

  `run-deps-audit` alone is not a sound gate. `mix_audit` resolves advisories
  from exactly one source — `mirego/elixir-security-advisories`, itself a sync
  of the GitHub Advisory Database — and anything that has not reached that
  mirror is not reported, at all. Observed on a consumer repo: `mix deps.audit`
  printed `No vulnerabilities found.` against a `mix.lock` that Hex flagged for
  three advisories, one of them HIGH (bandit `EEF-CVE-2026-74836`). The mirror
  clone was fully up to date, so this is not staleness that a fresh checkout or
  a cache-bust would fix — the advisories were simply not in the mirror.

  A security gate that reports green off data it never had is worse than no
  gate, because CI is trusted. Hex queries the live feed on every resolution,
  so the new check is current by construction. It parses the `VULNERABLE!`
  blocks `mix deps.get` prints, fails on any advisory not listed in
  `hex-advisory-ignore`, and — deliberately — fails *loudly* if Hex reports
  advisories that the parser cannot read, rather than passing quietly the way
  the tool it replaces did.

  `hex-advisory-ignore` matches the primary id or any `aka:` alias, so the
  GHSA ids already used with `mix_audit`'s `--ignore-advisory-ids` can be
  reused verbatim. Ignored advisories are still printed as notices.

  Off by default. Enabling it can red-line a repo whose deps carry an
  untriaged advisory, so adoption is per-repo and deliberate. Keep
  `run-deps-audit` on alongside it — the two sources are complementary, and
  neither is a superset of the other.

## [2.15.0] - 2026-08-15

### Changed

- `container-security.yml` — callers passing `upload-sarif: false` no longer
  have to grant `security-events: write`. Same defect v2.14.0 fixed in
  `trivy-repo.yml` (#49): the `trivy` job statically declared
  `security-events: write` + `actions: read`, and because GitHub validates a
  called workflow's declared job permissions at run creation — before any
  `if:` is evaluated — the existing step-level `if: inputs.upload-sarif`
  guards couldn't make the requirement conditional. Callers granting less hit
  a `startup_failure`, so private repos without Advanced Security were forced
  to authorise a permission the run never used.

  The job now declares **no `permissions:` block** and inherits the caller's
  grant. Callers with `upload-sarif: false` need `contents: read` alone.

  Unlike `trivy-repo.yml`, the SARIF work is **not** split into a separate
  job. There the split cost a second checkout; here it would cost a second
  pull of every matrix image, and this workflow is explicitly built for a
  fleet where disk is the binding constraint. The step-level `if:` guards
  already skip the upload work — omitting the declaration was always the
  load-bearing half of the fix, the split merely tidy.

  Caller impact matches #49: `upload-sarif: true` callers need no change;
  `upload-sarif: false` callers can drop `actions: read` and
  `security-events: write`; job names are unchanged so branch protection is
  unaffected; and a caller that opts in but forgets the scopes now fails at
  the upload step (403) rather than at startup.

  Covered by a new `integration-container-security-no-sarif` self-test job
  calling the reusable with `contents: read` alone.

## [2.14.0] - 2026-08-15

### Changed

- `trivy-repo.yml` — callers passing `upload-sarif: false` no longer have to
  grant `security-events: write`. The `trivy` job statically declared
  `security-events: write` + `actions: read` because the upload step needs
  them, so a caller granting less hit a `startup_failure` ("requests more than
  the caller allows"). Private repos without Advanced Security were therefore
  forced to authorise a permission the run never used — precisely the runs
  that opt out because the upload 403s. Observed in
  `HordiaLabs/fetcher-camoufox`.

  The SARIF scan + upload moved into a separate `sarif-upload` job
  (`if: inputs.upload-sarif && github.event_name != 'pull_request'`), and that
  job declares **no `permissions:` block at all** — it inherits the caller's.
  The omission is the actual fix, not the split: GitHub validates a called
  workflow's declared job permissions statically at run creation, *before* any
  `if:` is evaluated, so simply moving the declaration behind a condition
  still binds every caller. Splitting the jobs is what makes the work skippable;
  omitting the declaration is what makes the permission optional. Both are
  needed.

  The `trivy` job keeps a static `contents: read` — that one every caller can
  satisfy, so it stays pinned rather than inherited.

  The two jobs run in parallel rather than `needs:`-chained, preserving the
  old `if: always()` behaviour where findings reach the Security tab even when
  the table scan fails the build. Same number of Trivy invocations as before
  (the scan already ran twice, table then SARIF), now one per job.

  Caller impact:
  - `upload-sarif: true` — **no action needed**; keep granting `contents: read`,
    `actions: read`, `security-events: write`.
  - `upload-sarif: false` — **you can now drop `actions: read` and
    `security-events: write`** and grant `contents: read` alone.
  - Branch protection is unaffected — the `trivy` job keeps its name.
  - One regression: a caller that sets `upload-sarif: true` but forgets the
    extra scopes now fails at the upload step (403) rather than at startup.
    The scan still runs and still gates, so the blast radius is smaller, but
    the error surfaces later.

  Covered by a new `integration-trivy-no-sarif` self-test job that calls the
  reusable with `contents: read` alone, so a future `permissions:` block on
  `sarif-upload` fails CI instead of consumers. (#49)

### Fixed

- `dependabot-auto-merge.yml` — major bumps written without a minor component
  slipped through the `workflow_run` path's gate and auto-merged. The title
  heuristic required a dotted version
  (`from ([0-9]+)\.[0-9]+ … to ([0-9]+)\.[0-9]+`), but the GitHub-Actions
  ecosystem bumps bare majors — "Bump actions/setup-node from 6 to 7" — so the
  regex never matched, `is_major` stayed `no`, and the majors-want-a-human
  policy was bypassed. Seen live on HordiaLabs/fetcher-playwright #72
  (setup-node 6 → 7).

  The minor/patch part is now optional and a leading `v` is tolerated, so
  `from 6 to 7` and `from v3 to v4` classify as major alongside the dotted
  forms. Dotted behaviour is unchanged. Grouped updates still can't be
  classified from the title and are still treated as non-major.

  **Consumers pinning by SHA need a pin bump to pick this up.**

## [2.13.1] - 2026-08-15

### Fixed

- `elixir.yml` and `go.yml` — the Postgres readiness wait could pass before the
  server was actually accepting connections, so a consumer's first real
  connection intermittently failed with
  `FATAL 57P03 (cannot_connect_now) the database system is starting up`
  (seen downstream as `mix ecto.create` failing before any test ran).

  The probe was `docker exec ci-postgres pg_isready -U … -d …` with **no
  `-h`**, so it went over the Unix socket. On first init the postgres image
  starts a *temporary* server to run `initdb` and any init scripts, then stops
  it and starts the real one — and upstream starts that temporary server with
  `listen_addresses=''` ("does not listen on external TCP/IP",
  `docker-entrypoint.sh` → `docker_temp_server_start`). The socket probe
  therefore succeeded against the temporary server, the wait exited early, and
  the restart window was left exposed. Nothing was wrong with the timeout — the
  probe was answering about the wrong server.

  Both workflows now probe TCP (`-h 127.0.0.1 -p 5432`), which cannot pass
  early, since `pg_isready` exits 1 ("rejecting connections") for the whole
  restart window. They then confirm with one real `SELECT 1`, because
  `pg_isready` reports listener state rather than query-ability. The cap moved
  30s → 60s to accommodate the genuine two-phase startup, and a failure now
  dumps `docker logs` here rather than surfacing inside a consumer's migration
  or test step, where the cause is much harder to read.

## [2.13.0] - 2026-06-29

### Added

- Artifact uploads are now optional and storage-frugal across every workflow
  that writes to GitHub Actions storage (`python-uv.yml`, `go.yml`,
  `fastapi.yml`, `secret-scan.yml`, `docker-build.yml`). Two new inputs on each:
  - `upload-artifacts` (boolean, default `true`) — a master switch to turn off
    all artifact uploads in one place. Set it `false` (per repo or org-wide via
    a caller default) to stop consuming the account-wide Actions storage quota
    that recalculates every 6–12h. Per-artifact toggles (`upload-coverage`,
    `run-openapi-export`, `generate-sbom`) still apply when it's `true`.
  - `artifact-retention-days` (number, default `7`) — caps how long uploaded
    artifacts live so the quota frees sooner. Previously uploads inherited the
    repo default (often 90 days); the `docker-build.yml` SBOM was pinned at 30.
  Defaults keep current behavior (uploads on), so this is non-breaking.

### Changed

- `secret-scan.yml` — dropped `--verbose` from the gitleaks invocation. Findings
  still land in the SARIF report and still fail the job; verbose only flooded
  the run log with every scanned commit.

## [2.12.2] - 2026-06-29

### Fixed

- `secret-scan.yml` — the SARIF upload step is now `continue-on-error`, so an
  artifact-upload failure (e.g. when the account-wide Actions storage quota is
  exhausted) no longer turns an otherwise-clean scan red. The gitleaks step
  remains the gate. (#60)

## [2.12.1] - 2026-06-24

### Fixed

- `elixir.yml` — the `test-db` job's Postgres/Valkey now work on containerized
  self-hosted runners. The job used a `services:` block with the services
  reached at `localhost:5432`, which only works when the job runs on the runner
  host (GitHub-hosted). When the job runs inside a container with a sibling
  Docker daemon, a service's published port lands on the daemon host and
  `localhost:5432` is refused (the `services:` health check still passes — it
  probes inside the service container, masking the problem). Replaced the
  `services:` block with `docker run` Start steps that mirror the `go.yml`
  pattern (#57): poll readiness via `docker exec`, and on a containerized job
  (`/.dockerenv`) attach the service to the job's Docker network and export
  `DATABASE_URL`/`VALKEY_URL` pointing at its network IP. `always()` teardown
  stops the containers leaking across the persistent self-hosted workspace.
  GitHub-hosted runs are unchanged (still `localhost`). (#59)

## [2.12.0] - 2026-06-16

### Fixed

- `go.yml` — `postgres-enabled` integration tests now work on containerized
  self-hosted runners. The `Start Postgres` step published the port and pointed
  `DATABASE_URL` at `localhost:5432`, which only works when the job runs on the
  runner host (GitHub-hosted). When the job runs inside a container with a
  sibling Docker daemon, the published port lands on the daemon host and
  `localhost:5432` is refused (the `pg_isready` poll still passes — it uses
  `docker exec`, not TCP). The step now detects a containerized job
  (`/.dockerenv`), attaches the Postgres container to the job's Docker network,
  and points `DATABASE_URL` at that network IP. GitHub-hosted runs are
  unchanged (still `localhost`).

### Changed

- `opentofu.yml` — the non-mise `setup-opentofu` path now sets
  `tofu_wrapper: false`. The reusable runs `fmt`/`init`/`validate`/`plan`
  as plain `run:` steps and never reads the wrapper's captured
  stdout/stderr/exitcode outputs, so the Node shim only added a
  dependency and the trap it causes when `tofu` is invoked outside the
  wrapper. No effect on the mise path (which never installs it).

### Added

- Local git hooks via lefthook (`lefthook.yml` + `mise.toml`), dogfooding
  `examples/pre-push-hook.md`: pre-commit runs gitleaks (staged), yamllint
  and actionlint on staged files; pre-push mirrors `self-test.yml`
  byte-for-byte (actionlint, yamllint, composite-action YAML syntax via uv,
  full-history gitleaks) and blocks direct pushes to `main`
  (`ALLOW_MAIN_PUSH=1` to bypass). Tool versions are pinned in `mise.toml`
  to match the CI defaults; renovate's mise manager keeps them in step.
  One-time setup per clone: `mise install && lefthook install`.

## [2.11.0] - 2026-06-12

### Added

- `go.yml`, `elixir.yml`, `opentofu.yml`, `ansible.yml` — new `use-mise` input
  (default false): install the toolchain via the `setup-mise` composite from
  the consumer's `mise.toml` instead of `actions/setup-go` /
  `erlef/setup-beam` / `opentofu/setup-opentofu` / `actions/setup-python`.
  The `*-version` inputs are ignored on the mise path. go/ansible mise paths
  cache the module/pip dirs explicitly (the setup actions normally do this);
  opentofu's mise path writes `TF_API_TOKEN` to `~/.tofurc`
  (app.terraform.io) since `setup-opentofu` isn't there to do it. Brings every
  language workflow in line with the org's mise-first runtime policy.
- `setup-mise` — new `working-directory` input (default `.`) so `mise install`
  reads the mise.toml of a subdirectory project, matching the reusable
  workflows' `working-directory` semantics.
- Self-test — functional CI on top of the existing lint-only checks:
  a `composite-actions-smoke` job runs setup-mise/-trivy/-sops/-cosign/-go
  from the PR's code and asserts each tool answers `--version`, and three
  integration jobs run `python-uv.yml`, `go.yml` and `node-bun.yml`
  end-to-end against tiny fixture projects under `tests/fixtures/` via
  local-path `uses:` (executes the workflows from the PR's commit).

### Changed (hardening)

- All third-party actions (88 references, 23 actions) are now pinned to the
  full commit SHA of their **latest** release, with the version as a trailing
  comment (`uses: actions/checkout@df4cb1c0… # v6.0.3`). Renovate continues
  to manage them (digest + comment updates). Self-references
  (`nkg/github-actions/...@v2`) stay on the floating tag. Two majors were
  bumped to reach latest: `astral-sh/setup-uv` v7 → v8.2.0 and
  `sigstore/cosign-installer` v3 → v4.1.2 (inputs used by this repo are
  unchanged in both).
- Every job now sets `timeout-minutes` (5–45 depending on job class:
  lint ~10, language CI 30, docker-build 45) so a hung step can't occupy a
  runner indefinitely — previously ~16 workflows had no cap.
- `compose-validate.yml` gets an explicit `permissions: contents: read`;
  `komodo-deploy.yml` gets `permissions: {}` (pure API call, no checkout) —
  the last two workflows without explicit permissions blocks.

### Changed (version defaults → latest)

- All tool and runtime version defaults bumped to the current latest
  releases: Python 3.12 → 3.14 (python-uv, fastapi, scrapy, ansible,
  molecule, toml-lint), Go 1.23 → 1.26 (go.yml + setup-go), Elixir/OTP
  1.17/27 → 1.20/28, OpenTofu 1.8.0 → 1.12.1, actionlint 1.7.7 → 1.7.12,
  gitleaks 8.21.2 → 8.30.1, sops v3.9.1 → v3.13.1, age v1.2.0 → v1.3.1,
  `postgres:16-alpine` → `postgres:18-alpine`, `valkey:8` → `valkey:9`.
  Consumers that pin versions explicitly are unaffected; consumers on
  defaults get the newer runtimes. All bumped defaults now carry
  `# renovate:` hints where they were missing (sops, age, cosign,
  opentofu) so they can't silently go stale again.

### Fixed

- `setup-trivy` — bump the default Trivy version 0.57.1 → 0.71.0. The
  v0.57.1 release was deleted upstream, so the download URL 404'd and the
  action was silently broken for any caller on the default. Caught by the
  new composite smoke test on its first run.
- `setup-cosign` — default `cosign-version` is now a real pin (`v3.1.1`)
  instead of empty. cosign-installer v4 rejects an empty `cosign-release`
  (v3 treated it as "installer default"), which broke the composite's
  default path; also caught by the smoke test. Passing an explicit empty
  string is no longer supported.

### Removed

- `.github/dependabot.yml` — Renovate is the single dependency manager for
  this repo. Both were active and overlapped on the github-actions ecosystem
  (duplicate Monday PRs); Renovate additionally handles the
  `# renovate: datasource=…` version-pin comments that Dependabot can't.
  Fixture lockfiles under `tests/fixtures/` are excluded via `ignorePaths`.

### Changed

- `node-bun.yml`, `expo.yml` — the `use-mise` path now uses the `setup-mise`
  composite (full-path `@v2` ref) instead of a duplicated inline
  `curl https://mise.run | sh`, gaining the composite's tool-dir cache.
  Behaviour-preserving otherwise.
- `ansible.yml`, `molecule.yml`, `toml-lint.yml` (and self-test) — Python is
  now provisioned via uv (`astral-sh/setup-uv` + `uvx`/`uv run`) instead of
  `actions/setup-python` + global `pip install`, matching `python-uv.yml` and
  the v2.9.0 yamllint fix (setup-python can't provision Python on newer
  self-hosted runners). ansible/ansible-lint/molecule run in ephemeral uvx
  environments; `python-version` inputs still pin the interpreter (on
  `ansible.yml`'s mise path, uv uses the mise-provisioned interpreter
  instead).

## [2.10.0] - 2026-06-12

### Added

- `expo.yml` + `node-bun.yml` — cache the package-manager download dir on the
  `use-mise` path. The bun/node setup actions already cache their store, but
  `use-mise: true` skips them, so mise-path runs re-downloaded every build.
  Adds an `actions/cache` step (gated on `use-mise`) keyed on whichever
  lockfile exists, caching the resolved PM's dir (`~/.npm`, `~/.bun/install/cache`,
  `~/.cache/yarn`, `~/.local/share/pnpm/store`). No-op for the non-mise paths;
  additive. Follow-up to the v2.8.0 package-manager-agnostic work — biggest win
  on ephemeral GitHub-hosted runners (self-hosted already persists the dir).
- `dependabot-uv-lockfile.yml` — regenerates `uv.lock` on Dependabot PRs and
  pushes the result back onto the PR branch, keeping the resolved graph in sync
  when a bump (especially grouped/transitive) leaves the lockfile stale. The
  actor guard (`dependabot[bot]`) lives in the reusable; the caller stub only
  supplies the `pull_request` trigger and `contents: write`. Multi-dir aware
  via `directories` (newline/comma-separated), so a monorepo regenerates every
  subproject's lockfile in one job. Generalised from sproncy-distillery's
  `dependabot-lockfile.yml`.

## [2.9.0] - 2026-06-11

### Added

- `elixir.yml` — optional private-deps access (mirrors `go.yml`): set
  `deps-reader-client-id` + `deps-reader-repositories` (and pass the
  `DEPS_READER_PRIVATE_KEY` secret) and a scoped GitHub App token is minted
  via `setup-deps-reader` with git's credential helper wired before
  `mix deps.get`, so private hex/git deps resolve. Empty = no change for
  current callers.
- `elixir.yml` — optional DB-backed test job (`run-db-tests`, default false):
  runs `mix test` in a separate job with parameterized Postgres
  (`postgres-image`/`-user`/`-password`/`-db`) + Valkey (`valkey-image`)
  service containers, optional `mix ecto.create && ecto.migrate`
  (`run-ecto-setup`), and a derived `DATABASE_URL`/`VALKEY_URL` (override via
  `database-url`). When enabled, the main job's `mix test` step is skipped so
  the suite isn't run twice. Unblocks the DB-backed Elixir services
  (scraper-control, elixir_web_app, reddit_streamer, NamingThingsIsHardAPI)
  that previously had to hand-roll their CI for service containers.

### Fixed

- `lint-workflows.yml` — install yamllint via `uv` instead of
  `actions/setup-python@v6` + `pip`. setup-python can't provision Python on
  newer runners (Debian 13 self-hosted: "version '3.12' ... not found"), which
  failed the yamllint job for self-hosted consumers; uv is self-contained.
  Behaviour-preserving — still runs `yamllint <paths>` (honouring a consumer
  `.yamllint` config). Surfaced by HordiaLabs/NamingThingsIsHardExpoApp CI.

## [2.8.0] - 2026-06-10

### Added

- `expo.yml` + `node-bun.yml` — **package-manager-agnostic** toolchain.
  New `package-manager` input (`bun` default, or `npm`/`yarn`/`pnpm`) swaps
  the setup action (`setup-bun` vs `setup-node` + corepack) and derives the
  per-step commands; a `use-mise` input installs the toolchain from the
  repo's `mise.toml` instead (Node, and Bun if pinned), for mise-pinned apps.
  Added `node-version` to pair with the non-bun path.
- `expo.yml` — command-override escape hatch: `install-command`,
  `lint-command`, `typecheck-command`, `test-command` (empty = derive from
  the package manager). Brings it in line with `node-bun.yml`, and lets
  npm/`node:test`-style Expo apps point each step at their own scripts.

  Both changes are additive and behaviour-preserving for current callers:
  the defaults still resolve to the previous Bun commands
  (`bun install --frozen-lockfile`, `bun test`, `bunx tsc --noEmit`). The
  `*-command` defaults on `node-bun.yml` changed from literal Bun strings to
  empty (derive-from-PM), which is identical for the default `package-manager: bun`.
  Generalises the hand-rolled npm + mise CI in
  HordiaLabs/NamingThingsIsHardExpoApp so that repo can migrate onto the reusable.

## [2.7.0] - 2026-06-10

### Added

- `go.yml` — optional `gowork-off`. Set `gowork-off: true` to export
  `GOWORK=off` for every Go step, so a parent `go.work` (a workspace
  `replace` pointing a dependency at a local tree) can't mask a stale
  `go.mod` pin — the module resolves exactly as declared, matching a fresh
  single-module CI checkout. Default off — additive. Generalises the
  `GOWORK=off` dep-drift guard in `HordiaLabs/store-clickhouse`'s
  `make test-ci` / pre-push hook so any private-module consumer gets it.
- `go.yml` — optional `golangci-lint`. Set `run-golangci-lint: true` (with
  `golangci-lint-version` pinned to match a mise/`.tool-versions` entry, e.g.
  `"2.11.4"`) and the workflow installs the pinned binary and runs
  `golangci-lint run ./...` after `go mod download`. Pins via the official
  install script rather than `golangci-lint-action` so the version isn't
  coupled to the action's v1/v2 support matrix. Default off — additive, no
  change for current callers. Lets repos that lint via golangci-lint (e.g.
  `HordiaLabs/store-clickhouse`) drop their hand-rolled lint job and migrate
  onto `go.yml`.
- `go.yml` — optional throwaway Postgres for DB-gated integration tests.
  Set `postgres-enabled: true` (with optional `postgres-image` / `-user` /
  `-password` / `-db`) and the workflow starts a Postgres container before
  the test step and exports `DATABASE_URL` into the job env, so tests that
  skip when `DATABASE_URL` is unset actually run in CI. Implemented as a
  conditional `docker run` step rather than a `services:` block on purpose —
  a `services:` map can't be gated by an input, so this keeps Postgres fully
  opt-in and zero-cost for non-DB consumers. Default off — additive, no
  change for current callers. Generalises the hand-rolled Postgres service
  in `HordiaLabs/store-postgres`'s CI so that repo can migrate onto `go.yml`.
- `docker-build.yml` — optional private-deps access *inside the build*.
  Set `deps-reader-client-id` + `deps-reader-repositories` (and pass the
  `DEPS_READER_PRIVATE_KEY` secret) and the workflow mints a scoped App
  token via `setup-token` and injects it as the `github_token` BuildKit
  secret, merged with any `build-secrets`. Lets a Dockerfile that pulls
  private modules build through the reusable without the caller minting the
  token itself (which a reusable can't accept from a step output). Empty
  `deps-reader-client-id` keeps existing behaviour — additive.
- `dependabot-auto-merge.yml` — `use-auto-merge` input (default `true`) plus a
  `workflow_run` trigger path, so the workflow works on **Free-plan private
  repos**. GitHub gates native auto-merge (`gh pr merge --auto`) to
  Team/Enterprise on private repos; setting `use-auto-merge: false` and
  triggering on `workflow_run` (after CI succeeds) resolves the Dependabot PR
  for that run and merges it immediately instead. The default `pull_request`
  path is unchanged — fully backwards-compatible for current callers. Major
  bumps are gated accurately via `fetch-metadata` on the `pull_request` path
  and best-effort from the PR title on the `workflow_run` path (grouped
  updates are treated as non-major). Generalises the inert
  `dependabot-auto-merge.yml` that HordiaLabs/extractor-llm hit on the Free
  plan. See examples/README.md for both stubs.

## [2.6.0] - 2026-06-10

### Added

- `go.yml` — optional private-deps access. Set `deps-reader-client-id` +
  `deps-reader-repositories` (and pass the `DEPS_READER_PRIVATE_KEY` secret)
  and the workflow mints a scoped GitHub App token via `setup-deps-reader`
  and wires git's credential helper before `go mod download`, so GOPRIVATE
  modules behind private repos resolve. Empty `deps-reader-client-id` keeps
  the existing public-only behaviour — additive, no change for current callers.
- `go.yml` — optional `go test -fuzz` smoke pass: `run-fuzz` (default false)
  with `fuzz-target` (anchored `^NAME$`), `fuzz-time` (default `30s`), and
  `fuzz-package` (default `./...`). Runs after the test step; corpus
  additions are discarded.
- `docker-build.yml` — `build-secrets` input, forwarded to BuildKit as
  `--mount=type=secret` id=value pairs. Lets a Dockerfile consume a
  private-deps token (e.g. `github_token`) minted in the caller without
  baking it into image layers. Empty default — no change for current callers.

  These generalise the hand-rolled pattern in
  HordiaLabs/extractor-jsonpath (private `scraper-core` module + a 30s
  FuzzExtract smoke pass), so that repo's CI can migrate onto the reusables.
  Code merged in #35; this entry restores the changelog note dropped in that
  squash-merge.

## [2.5.0] - 2026-06-10

### Added

- `playwright-integration.yml` — new reusable that runs integration tests
  inside the official `mcr.microsoft.com/playwright` image (Chromium +
  deps preinstalled), so jobs drive a real headless browser without
  downloading browser binaries each run. Handles the image's quirks
  (no bun, no `unzip`) and optional private-registry npm auth via
  `npm-scope` + the `NODE_AUTH_TOKEN` secret. Generalised from
  `HordiaLabs/fetcher-playwright`'s bespoke integration job; intended for
  the browser-fetcher fleet (`fetcher-playwright`, `fetcher-camoufox`, …).

## [2.4.1] - 2026-06-10

### Changed

- Bumped pinned third-party action versions used by the composites and
  reusables: `actions/setup-go@v6` (in `setup-go`), `actions/cache@v5`
  (in `setup-mise`), and `pozil/auto-assign-issue@v4` (in `auto-assign`)
  (#31).

### Documentation

- Synced README/examples to the `nkg/github-actions` owner and `@v2`
  pins, corrected the `elixir.yml` description and added the missing
  `stale-run-cleanup.yml` row, and added examples for every reusable +
  composite action (#30).

## [2.4.0] - 2026-06-10

### Added

- `setup-token` — optional `permission-*` inputs for least-privilege
  scoping: `permission-contents`, `permission-pull-requests`,
  `permission-issues`, `permission-actions`, `permission-checks`,
  `permission-statuses`, `permission-deployments`, `permission-packages`,
  `permission-workflows` (each `read`/`write`, default empty). Setting any
  restricts the minted token to exactly those permissions (a subset of the
  App installation's); leaving them all empty keeps the existing
  full-installation behaviour. Passed straight through to
  `actions/create-github-app-token`. Additive — no change for current
  callers.

### Changed

- Dependabot `github-actions` group bump (2 updates) for pinned action
  versions used by the reusables.

## [2.3.0] - 2026-06-06

### Fixed

- `claude-code-review.yml` no longer uses the `code-review@claude-code-plugins`
  plugin by default — it is **broken on Claude Code 2.1.x**: the plugin spawns
  a `claude-haiku-4-5-20251001` subagent that doesn't exist (`Error: Agent type
  '...' not found`), so the review ran and billed but produced **zero comments**
  ("No buffered inline comments"). The default now uses a direct review prompt
  plus the inline-comment tool (verified posting 3 inline comments + a summary
  on a test PR). `plugins` / `plugin-marketplace` inputs default to empty;
  callers can still opt back into a plugin or pass a custom `prompt`. This was
  the real "Claude isn't reviewing" cause — combined with the v2.2.0
  `allowedTools` default, reviews now post.

## [2.2.0] - 2026-06-06

### Fixed

- `claude-code-review.yml` now defaults `claude_args` to Anthropic's
  documented PR-review tool set
  (`--allowedTools "mcp__github_inline_comment__create_inline_comment,Bash(gh pr comment:*),Bash(gh pr diff:*),Bash(gh pr view:*)"`).
  Previously `claude_args` was empty, so the inline-comment MCP tool was
  denied — the review ran (and billed) but posted nothing ("No buffered
  inline comments", `permission_denials_count` > 0). Callers passing their
  own `claude-args` still override it. This is the actual reason reviews
  weren't appearing; unrelated to the upstream tsconfig crash (#1205).

## [2.1.0] - 2026-06-06

### Changed

- `claude-code-review.yml` now marks the upstream `claude-code-action`
  step `continue-on-error: true`, making the automated review an
  **advisory** check that can never block a PR. This shields consumers
  from the upstream Claude Code 2.1.98 SDK crash ("directory mismatch
  for tsconfig.json", anthropics/claude-code-action#1205) — non-fatal
  log noise on `pull_request` triggers, but it can turn fatal on large
  checkouts. Findings are still posted as PR comments. The `@claude` bot
  (`claude.yml`) is intentionally left blocking so failed invocations
  stay visible.

## [2.0.0] - 2026-06-01

### Changed

- **BREAKING (consumers): every reusable workflow now parses its
  `runs-on` input with `fromJSON`, so the value must be a JSON array
  string** — e.g. `'["ubuntu-latest"]'` or
  `'["self-hosted", "linux", "x64"]'`. Previously most reusables took
  `runs-on` as a bare scalar string. A caller still passing
  `runs-on: ubuntu-latest` (or an unquoted `'[self-hosted, linux, x64]'`)
  will fail to schedule — the value is taken as a single literal label,
  no runner matches, and the job queues to the 24h timeout. Effective
  defaults are unchanged: `'["ubuntu-latest"]'` everywhere except the
  `claude*` bot workflows, which default to the self-hosted pool. This
  completes the migration started piecemeal in #17/#18/#21 by converting
  all 23 remaining reusables in one pass; `examples/README.md` callers
  are updated to the JSON form. Per SemVer this is a breaking input
  change for consumers.

## [1.3.0] - 2026-06-01

### Added

- `setup-token` — composite action that mints a short-lived GitHub App
  installation token via `actions/create-github-app-token@v3` and exposes
  it (plus `installation-id` and `app-slug`) as outputs. The generic
  token-minting building block for steps that need to act as the App (gh
  CLI, API calls, pushes that re-trigger workflows). Unlike
  `setup-deps-reader` it does **not** touch git config — use that one when
  you need private-deps fetches over git. Scope with `repositories`; empty
  grants installation-wide access under `owner`.

- `elixir.yml` — `run-deps-audit` input (default `false`) that runs
  `mix deps.audit` (the `mix_audit` package) to scan `mix.lock` for
  dependencies with known CVEs. Complements the existing `run-hex-audit`
  (retired-package check) and `run-sobelow` (Phoenix security scanner)
  inputs. Requires the consumer to depend on `{:mix_audit, "~> 2.1",
  only: [:dev, :test]}`. Additive and off by default, so no behaviour
  change for current callers.

- `stale-run-cleanup.yml` — scheduled reusable workflow that cancels
  **superseded** queued runs (older queued runs for a `(workflow,
  head_branch)` that already has a newer run) so re-pushes/rebases don't
  stack up on a shared self-hosted runner pool. Cancels by supersession,
  never by age alone — a run merely waiting on a busy runner is left to
  take its turn. A `min-age-minutes` grace period avoids racing rapid
  successive pushes (which a consumer's `concurrency:` block already
  handles at push time). `dry-run` input for safe trials. Caller wires
  the `schedule:` cron; see `examples/README.md`.

### Fixed

- `lint-workflows.yml` — parse `runs-on` with `fromJSON` so a self-hosted
  pool passed as a JSON array string is honoured instead of being taken
  as a single literal label; the `lint` jobs had been queuing to the 24h
  cancel. `self-test.yml` caller corrected to valid JSON. Also silenced
  an intentional `SC2086` word-split in `stale-run-cleanup.yml` that the
  now-running actionlint job surfaced (#21).
- `claude-code-review.yml` — skip Dependabot PRs so the review bot no
  longer runs on automated dependency PRs (#20).

## [1.2.2] - 2026-05-27

### Fixed

- `auto-assign.yml` and `claude.yml` — parse the `runs-on` input with
  `fromJSON` so a self-hosted pool default is honoured instead of
  stalling queued jobs (#18).

## [1.2.1] - 2026-05-27

### Fixed

- `claude-code-review.yml` — parse the `runs-on` input with `fromJSON`
  so multi-label self-hosted pools schedule correctly (#17).

## [1.2.0] - 2026-05-21

### Added

- `trivy-repo.yml` — reusable workflow that runs Trivy in `fs`
  (filesystem/lockfile CVE scan) or `config` (IaC misconfiguration:
  Terraform, Kubernetes, Dockerfile, Helm) mode against the
  checked-out repo. Complements the existing `container-security.yml`,
  which scans built images. tfsec is intentionally not used —
  Aqua merged tfsec into Trivy, and `scan-type: config` is the
  maintained successor with the same Terraform check coverage. SARIF
  upload is tagged with a per-scan-type category so `fs` and `config`
  findings don't overwrite each other in the Security tab.

- `auto-revert-on-main-failure.yml` — reusable workflow that opens a
  revert PR when CI on the default branch fails after a merge. For
  private repos on the GitHub free plan, branch-protection rules are
  unavailable, so there's no server-side gate against merging a red PR;
  this reacts after the fact. Caller declares the `workflow_run` trigger
  and an if-guard (the trigger has to live in the caller because GitHub
  only evaluates `workflow_run` events on the default-branch copy), then
  passes `bad-sha` and `failed-run-url` to the reusable. The reusable
  bails if main has moved past the failing commit, if the failing commit
  is itself a revert, or if a revert PR for that SHA already exists.
  Does **not** auto-merge — review the revert PR and decide whether to
  merge (revert) or close (fix-forward). Lifted from
  sproncy/ReactNativeApp#170.

- `examples/README.md` stub for `actions/labeler`. Not shipped as a
  reusable because every repo's label taxonomy is different — the
  per-repo `.github/labeler.yml` config carries the value and a
  wrapper would add nothing on top of the 5-line action invocation.

### Changed

- Claude reusables (`claude.yml`, `claude-code-review.yml`) now default
  `runs-on` to the self-hosted pool, with documented required
  permissions and a one-time validation note for adopters.

## [1.1.2] - 2026-05-18

### Fixed

- `claude-code-review.yml` declared `pull-requests: read` and
  `issues: read`, but `anthropics/claude-code-action@v1` needs `write`
  on both to post review comments back on the PR. The old defaults
  would have made every adopted review bot silently fail to comment.
  Bumped to `write`; mirrors the working local copy in sproncy-accord.

## [1.1.1] - 2026-05-18

### Fixed

- `setup-deps-reader` composite now purges any pre-existing
  `url.*.insteadOf` entries from `~/.gitconfig` before installing the
  credential helper. Persistent self-hosted runners that previously
  ran an inline `git config --global url.<token>@github.com/.insteadOf
  https://github.com/` pattern (which is what every HordiaLabs and
  Sproncy CI used before they adopted the credential.helper approach)
  carry the stale rewrite across jobs — git evaluates url.insteadOf
  before consulting credential helpers, so it silently substitutes
  the now-expired baked-in token into every github.com URL and the
  fresh token from the helper never gets used. GitHub then 401s with
  the misleading `Invalid username or token. Password authentication
  is not supported.` message. Diagnosed in
  sproncy/sproncy-distillery#128; same `--remove-section` cleanup
  mirrored here so the next adopter doesn't hit the same trap.

## [1.1.0] - 2026-05-16

### Added

- **Phase 4 — Cross-org workflows (lifted from HordiaLabs + Regularmusic):**
  - `dependabot-auto-merge.yml` — auto-merges Dependabot PRs once required
    checks pass. `merge-strategy` input (squash/merge/rebase) and
    `auto-merge-major` toggle (default false). Lift from
    HordiaLabs/store-clickhouse.
  - `molecule.yml` — matrix `molecule test` across a list of Ansible
    roles. Collapses the per-role-job repetition seen in
    Regularmusic/iac (14 near-identical jobs → 1 matrix). Inputs cover
    driver, scenario, requirements file.
  - `toml-lint.yml` — taplo `fmt --check` plus Python `tomllib` parse
    over every `*.toml`. Two independent jobs so consumers can disable
    either. Lift from Regularmusic/komodo.
  - `turbo.yml` — Bun + Turborepo with `.turbo` cache, configurable
    tasks + optional workspace `--filter`. Designed to compose with
    `dorny/paths-filter` in the caller stub. Lift from
    Regularmusic/web-platform.
  - `bats.yml` — bats-core test runner + companion shellcheck job.
    Both jobs opt-out. shellcheck-paths auto-detects scripts/, tests/,
    bin/ when blank. Pattern observed across sproncy-secrets,
    GitHub-runners, monitoring_stack, scraper-skills, and
    Regularmusic/iac.

### Changed

- Dependabot-driven action bumps (PR #3, grouped):
  - `actions/upload-artifact` v4 → v7
  - `actions/setup-python` v5 → v6
  - `actions/cache` v4 → v5
  - `astral-sh/setup-uv` v4 → v7
  - `docker/setup-qemu-action` v3 → v4
  - `docker/setup-buildx-action` v3 → v4
  - `docker/login-action` v3 → v4
  - `docker/metadata-action` v5 → v6
  - `docker/build-push-action` v6 → v7
- All bumps are major versions; none of them carry a breaking change
  observable from the workflow inputs this repo exposes.

## [1.0.0] - 2026-05-15

First usable release. Prior commits on `main` shipped only a placeholder
README; everything below is the actual content of this repo.

### Added

- **Phase 1 — Security & bot bundle:**
  - `claude.yml` — reusable wrapper around `anthropics/claude-code-action`
    for the `@claude` on-demand bot. Mention-detection condition is inside
    the reusable so consumers don't copy-paste it.
  - `claude-code-review.yml` — automated Claude PR review with optional
    author/contributor filters.
  - `auto-assign.yml` — assigns new issues and PRs to a configurable user
    list (default `nkg`).
  - `secret-scan.yml` — installs the OSS `gitleaks` binary (no license
    required) and scans PR diff or full history depending on event.
  - `container-security.yml` — Trivy scan of every image in a compose
    file or an explicit list. Uploads SARIF to GitHub Security on push,
    reclaims runner disk after scanning.
  - `sops-audit.yml` — verifies SOPS encryption, scans for plaintext
    secrets, optional shellcheck and `.sops.yaml` CHANGELOG enforcement.
  - `lint-workflows.yml` — actionlint + yamllint reusable, complementing
    this repo's own `self-test.yml`.
- `.github/actionlint.yaml` — declares the Sproncy custom self-hosted
  runner labels (`dind`, `fast`, `slow`) so actionlint doesn't false-positive.

- **Phase 2 — Stack coverage:**
  - `go.yml` — gofmt, go vet, optional staticcheck + govulncheck,
    test with race + coverage upload.
  - `scrapy.yml` — uv-managed Scrapy project: ruff + pytest +
    `scrapy list` + `scrapy check` (contract tests) + optional
    single-item smoke crawl via `CLOSESPIDER_ITEMCOUNT=1`.
  - `fastapi.yml` — python-uv set of checks plus app-import smoke,
    OpenAPI schema export to an artifact, optional schema-drift diff
    against a committed baseline.
  - `compose-validate.yml` — generalised from `monitoring_stack`. Uses
    `docker compose config --quiet` across profiles. Supports env-vars
    input and extra-validator scripts.
  - `komodo-deploy.yml` — POSTs to Komodo's `/api/execute` endpoint
    (DeployStack, RunBuild, ExecuteProcedure, …). Optional
    poll-until-complete via `/read GetUpdate`.
- **Phase 3a — Hardening existing workflows (all additions are opt-in,
  default off — no behaviour change for current consumers):**
  - `python-uv.yml`: `run-pip-audit`, `run-bandit` toggles
    (`uvx pip-audit`, `uvx bandit`).
  - `elixir.yml`: `run-hex-audit` (`mix hex.audit`),
    `run-sobelow` (Phoenix security scanner via `mix archive.install`).
  - `node-bun.yml`: `run-audit` toggle (`bun pm audit`).
  - `docker-build.yml`: `run-trivy-scan` (scans pushed image by digest,
    SARIF upload on non-PR), `sign-image` (cosign keyless OIDC, signs
    every tag at the same digest), `generate-sbom` (anchore/sbom-action,
    SPDX-JSON, 30-day artifact retention). All three short-circuit
    silently when `push: false`. `id-token: write` and
    `security-events: write` permissions are now always declared.

- **Phase 3b — New composite actions & housekeeping:**
  - `setup-go` — thin wrapper over `actions/setup-go@v5` for org-wide
    Go version pinning.
  - `setup-trivy` — pinned Trivy CLI install (linux/macOS × amd64/arm64).
    Uses GitHub release tarball + `sudo install` for predictable perms.
  - `setup-cosign` — wraps `sigstore/cosign-installer@v3`. Single
    point for pinning the cosign release across the org.
  - `setup-deps-reader` — generalised from `sproncy-distillery`'s
    `setup-sproncy`. Mints a scoped GitHub App installation token,
    configures git via a per-job `credential.helper store` file
    (not `--global insteadOf`, which uv/hex/go subprocess fetches
    didn't honour reliably).
  - `.github/dependabot.yml` — weekly `github-actions` bumps for this
    repo itself.
  - `self-test.yml` now dogfoods `lint-workflows.yml` (was three
    inline jobs).

### Fixed

- `setup-sops` composite hardcoded `linux.amd64` — broken for arm and
  macOS runners. Now detects `RUNNER_OS` + `uname -m`, supports
  linux/darwin × amd64/arm64. Uses `sudo install` instead of
  `chmod` so the binary lands with correct perms.

### Changed

- `README.md` rewritten: replaced `<org>/ci` placeholder with the real
  `nkg/github-actions` slug, regrouped workflow table by purpose
  (build/test, security, bot), documented the runner strategy.
- `examples/README.md` extended with consumer stubs for every new workflow.
- Bumped `actions/checkout` from `@v4` to `@v6` across all existing
  workflows for consistency with new files.

[Unreleased]: https://github.com/nkg/github-actions/compare/v3.8.0...HEAD
[3.8.0]: https://github.com/nkg/github-actions/compare/v3.7.0...v3.8.0
[3.7.0]: https://github.com/nkg/github-actions/compare/v3.6.0...v3.7.0
[3.6.0]: https://github.com/nkg/github-actions/compare/v3.5.0...v3.6.0
[3.5.0]: https://github.com/nkg/github-actions/compare/v3.4.0...v3.5.0
[3.4.0]: https://github.com/nkg/github-actions/compare/v3.3.0...v3.4.0
[3.3.0]: https://github.com/nkg/github-actions/compare/v3.2.1...v3.3.0
[3.2.1]: https://github.com/nkg/github-actions/compare/v3.2.0...v3.2.1
[3.2.0]: https://github.com/nkg/github-actions/compare/v3.1.0...v3.2.0
[3.1.0]: https://github.com/nkg/github-actions/compare/v3.0.1...v3.1.0
[3.0.1]: https://github.com/nkg/github-actions/compare/v3.0.0...v3.0.1
[3.0.0]: https://github.com/nkg/github-actions/compare/v2.17.0...v3.0.0
[2.17.0]: https://github.com/nkg/github-actions/compare/v2.16.0...v2.17.0
[2.16.0]: https://github.com/nkg/github-actions/compare/v2.15.0...v2.16.0
[2.15.0]: https://github.com/nkg/github-actions/compare/v2.14.0...v2.15.0
[2.14.0]: https://github.com/nkg/github-actions/compare/v2.13.1...v2.14.0
[2.13.1]: https://github.com/nkg/github-actions/compare/v2.13.0...v2.13.1
[2.13.0]: https://github.com/nkg/github-actions/compare/v2.12.2...v2.13.0
[2.12.2]: https://github.com/nkg/github-actions/compare/v2.12.1...v2.12.2
[2.12.1]: https://github.com/nkg/github-actions/compare/v2.12.0...v2.12.1
[2.12.0]: https://github.com/nkg/github-actions/compare/v2.11.0...v2.12.0
[2.11.0]: https://github.com/nkg/github-actions/compare/v2.10.0...v2.11.0
[2.10.0]: https://github.com/nkg/github-actions/compare/v2.9.0...v2.10.0
[2.9.0]: https://github.com/nkg/github-actions/compare/v2.8.0...v2.9.0
[2.8.0]: https://github.com/nkg/github-actions/compare/v2.7.0...v2.8.0
[2.7.0]: https://github.com/nkg/github-actions/compare/v2.6.0...v2.7.0
[2.6.0]: https://github.com/nkg/github-actions/compare/v2.5.0...v2.6.0
[2.5.0]: https://github.com/nkg/github-actions/compare/v2.4.1...v2.5.0
[2.4.1]: https://github.com/nkg/github-actions/compare/v2.4.0...v2.4.1
[2.4.0]: https://github.com/nkg/github-actions/compare/v2.3.0...v2.4.0
[2.3.0]: https://github.com/nkg/github-actions/compare/v2.2.0...v2.3.0
[2.2.0]: https://github.com/nkg/github-actions/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/nkg/github-actions/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/nkg/github-actions/compare/v1.3.0...v2.0.0
[1.3.0]: https://github.com/nkg/github-actions/compare/v1.2.2...v1.3.0
[1.2.2]: https://github.com/nkg/github-actions/compare/v1.2.1...v1.2.2
[1.2.1]: https://github.com/nkg/github-actions/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/nkg/github-actions/compare/v1.1.2...v1.2.0
[1.1.2]: https://github.com/nkg/github-actions/compare/v1.1.1...v1.1.2
[1.1.1]: https://github.com/nkg/github-actions/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/nkg/github-actions/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/nkg/github-actions/releases/tag/v1.0.0
