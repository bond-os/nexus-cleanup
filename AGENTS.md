# AGENTS.md

Conventions for `nexus-proxy-cleanup` — a Nushell tool that deletes obsolete component
versions from Nexus 3 **proxy** repositories, keeping the newest N per component and
architecture, and — only when named and explicitly allowed — dated build directories from **raw
hosted** repositories.

This file takes precedence over the global conventions where the two differ. Deliberate
exceptions are recorded below **with their rationale** — do not "fix" them.

## Runtime

The repository holds code in three areas, and the language rule differs between them:

| Area | What | Rule |
|---|---|---|
| **The tool** | `nexus-cleanup.nu`, `nexus-cleanup/`, everything inside the container image | Nushell only, no external binaries (below) |
| **Tests and dev tools** | `tests/`, `tools/` | Nushell — they exercise the tool and share its runtime |
| **Maintenance automation** | release, commit checks, image build and smoke check, dependency updates (`.github/`, release, commitlint and Renovate config) | established third-party tools, *configured rather than written*; shell only as glue around them |

The Nushell-only rule exists so that the tool runs from an image holding nothing but Nushell. It
does not extend to the machinery that releases the tool: reimplementing a release bot or a commit
linter in Nushell would be code to maintain with no runtime benefit. Conversely, nothing from the
maintenance area may enter the image or become a runtime dependency of the tool.

For the tool, tests and dev tools:

- **Nushell only.** Version floor **0.117.0**. Pinned CI image:
  `ghcr.io/nushell/nushell:0.117.0-alpine` — referenced by tag and digest in CI and the
  `Containerfile`; see [Dependency updates](#dependency-updates).
- The floor is set by features the tool relies on: `sort-by --custom` with a two-argument
  comparator closure, and `http get`/`http delete` with `--full`, `--allow-errors`,
  `--max-time` and `--user`/`--password`.
- No external binaries at runtime — no `curl`, no `jq`, no Python. A complete run must work in
  an image that holds only Nushell and its standard library.
- Nushell breaks compatibility between minor releases. Raising the floor means re-running the
  suite in the new image, not just bumping a number — which is what the Nushell update pull
  request's required checks do.

**varlock is an optional external wrapper**, like Docker: it injects `NEXUS_*` into one command
(`varlock run -- …`) for developers recording fixtures and operators trying a file locally. It
is not a dev tool this project writes, so the Nushell rule does not apply to it, and it never
enters the image, the tool or a generated pipeline. The tool reads only its process environment;
exported variables work everywhere varlock does. The repository's `.env.schema` and the
`init --env varlock` template are data for it, not code.

## Layout

```
nexus-cleanup.nu          # entrypoint: flags -> module calls -> exit code, nothing else
nexus-cleanup/
  mod.nu                  # public surface
  config.nu               # env + flag resolution and validation
  api.nu                  # client record, retry, pagination, repo/component/delete
  variants.nu             # per-format architecture/variant adapters
  versions.nu             # generic / debian / rpm / date comparators
  scopes.nu               # per-format scope (release / section) derivation
  paths.nu                # --from-path matching: name and version from the asset path
  policy.nu               # grouping, ordering, keep/delete/skip decisions
  report.nu               # record schema, aggregate, json/csv encoding
  run.nu                  # orchestration: enumerate, plan, delete, emit
  scaffold.nu             # `init`: render the templates, write them without overwriting;
                          # `upgrade`: move the pins `init` wrote to this release
  templates/              # what `init` writes, stored at the path it is written to
    common/               # always: ci/run-configs.sh, configs/example.yaml, dotfiles
    ci/<system>/          # gitlab, forgejo, jenkins-docker, jenkins-sh
    editors/<editor>/     # vscode, intellij
    env/<tool>/           # varlock: .env.schema and .gitignore, with --env only
  version.nu              # VERSION; rewritten by release-please, never by hand
tools/
  record-fixtures.nu      # development only; records redacted fixtures from a live Nexus
  generate-config-schema.nu # development only; writes schema/ from the config key table
  render-examples.nu      # development only; writes examples/<system>/ from the templates
schema/
  config.schema.json      # generated; JSON Schema for --config files, pinned by release tag
examples/
  configs/                # gallery of configuration files
  gitlab/ forgejo/ jenkins-docker/ jenkins-sh/
                          # generated: `init` output plus release markers; never edit by hand
tests/
  fixtures/<format>/      # recorded, redacted Nexus API responses
  test-*.nu               # std assert tests
  run-tests.nu            # runner
Containerfile             # release image: COPY only, no RUN
.dockerignore             # allow-list: only the tool and packaging/ reach the build
packaging/
  nexus-cleanup           # launcher on PATH and image ENTRYPOINT
.github/
  workflows/              # tests (+ image check), commits, release
  scripts/image-smoke.sh  # hermetic image checks, shared by PR CI and release
  scripts/nushell-checksum.sh # the Forgejo template's Nushell tarball against its checksum
release-please-config.json, .release-please-manifest.json, .commitlintrc.yaml
renovate.json             # dependency updates, read by the hosted Mend Renovate App
```

`tools/` is development-time only. The shipped module never reads it and the container image
does not need it.

In the image the tool lives in `/opt/nexus-cleanup`, the launcher in `/usr/local/bin`, and the
working directory `/work` is empty — CI systems mount their workspace there, which would hide
anything installed in it. The launcher `exec`s `nu /opt/nexus-cleanup/nexus-cleanup.nu` with its
arguments passed through by `def --wrapped`; do not replace it with a symlink, because Nushell
resolves the entrypoint's relative `use ./nexus-cleanup/…` against the symlink's directory and
fails to find the module.

## Tests

```bash
nu tests/run-tests.nu
```

Runs every `tests/test-*.nu`; non-zero exit on failure. The suite is hermetic — it never
contacts a Nexus. Run it inside the pinned image before calling work done.

Importing the module must stay inert: `nu -c 'use nexus-cleanup'` makes no request and prints
nothing.

**Test hosts are chosen by meaning, from two reserved names:**

- **`.invalid` — never usable.** The recorded fixtures' redaction placeholder
  (`nexus.example.invalid`, `PLACEHOLDER_HOST`) and inputs the URL checks must refuse.
- **`.test` — accepted, never contacted.** Every URL a test expects the tool to accept: base
  URLs in tests (`https://nexus.test`, `https://from-env.test` where the source matters) and
  URLs in the configuration fixtures under `tests/fixtures/config/`.

`config resolve` refuses `.invalid` hosts as placeholders, so a redacted fixture URL that ever
reached a configuration would be refused before any request. Do not "unify" the two by moving
the fixtures to `.test`: that rewrites hundreds of recorded lines whose diffs are meant to show
only what Nexus changed, and makes a redacted URL look like a working address.

## Commits and merging

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/) and are
checked by commitlint with the stock `@commitlint/config-conventional` preset
(`.commitlintrc.yaml`) — every commit of every pull request, in CI. The preset is used unmodified
so the same check runs anywhere without project-specific rules to remember.

Pull requests land on `main` by **rebase merge only**; squash and merge commits are disabled.
This is deliberate: release-please derives versions and the changelog from the commits on
`main`, so each commit must reach `main` exactly as the check validated it. Squashing would
collapse a branch's `feat:`/`fix:`/`docs:` commits into one changelog line chosen at merge time.
Keep commits atomic and reword them before review rather than after.

The CI check is the gate (`.github/workflows/commits.yml`, which pins exact commitlint versions;
the hook below uses the same ones). A local hook is optional:

```bash
printf '#!/bin/sh\nexec npx --yes -p @commitlint/cli@21.3.0 -p @commitlint/config-conventional@21.3.0 commitlint --edit "$1"\n' > .git/hooks/commit-msg
chmod +x .git/hooks/commit-msg
```

## Releases

Releases are cut by [release-please](https://github.com/googleapis/release-please) from the
commits on `main` (`release-please-config.json`, `.release-please-manifest.json`,
`.github/workflows/release.yml`).

```
merge to main --> release-please opens/updates the release PR (version + CHANGELOG.md)
                     | maintainer merges the release PR
                     v
                  tag vX.Y.Z + GitHub Release        (same workflow run)
                     v
                  tests --> build, smoke, push X.Y.Z and X.Y --> attest
```

- **Versioning.** Conventional Commits decide the bump. Below 1.0 a breaking change bumps the
  minor (`bump-minor-pre-major`); the first release is `0.1.0` (`initial-version`). Do not hand-
  edit versions: `nexus-cleanup/version.nu` is the single source, rewritten by release-please via
  its `x-release-please-version` marker. The tool's `--version`, the report's `tool_version` and
  the image's version label all read it, and the release job refuses to publish if it disagrees
  with the release.
- **The changelog shows behaviour.** `feat`, `fix`, `perf` and `revert` are listed; `docs`,
  `test`, `ci`, `chore`, `refactor`, `build` and `style` are hidden. Operators read the changelog
  to decide whether to move a pinned version.
- **Image tags are `X.Y.Z` and `X.Y` — never `latest`.** A scheduled cleanup on a floating tag
  would silently pick up new deletion behaviour. `X.Y` only ever moves to a patch release, which
  below 1.0 means fixes only. Do not add `latest`, a major-only tag, or an `edge`/`main` tag.
- **Publishing is gated on `release_created`, not on a tag push.** A separate tag-triggered
  workflow would let anyone with push access publish an image by pushing a `v*` tag. Keeping
  `publish` in the run that created the release makes the merged release PR the only way in.
- **A failed `publish` is re-run, not re-released.** The tag and Release already exist; re-running
  the failed job builds the same commit and pushes the same tags. Releases are immutable, so a
  release with wrong *content* is fixed by the next patch release, never by moving its tag.
- **The image is checked on every pull request** by the `image` job in `tests.yml`, with the same
  smoke script the release uses (`.github/scripts/image-smoke.sh`). Keep the `Containerfile`
  `COPY`-only: a `RUN` step would need QEMU for `arm64` and `arm/v7`.

### The release App

release-please authenticates as a GitHub App, because pull requests and tags created with
`GITHUB_TOKEN` trigger no workflows — the release PR would never get its required checks. The
App's private key is the one long-lived credential in the repository, so everything around it is
arranged to limit who can read it and what it can do. These are security controls; do not
loosen them for convenience.

- **The key is readable only from `main`.** `RELEASE_APP_CLIENT_ID` and
  `RELEASE_APP_PRIVATE_KEY` are secrets of the `release` *environment*, whose deployment branch
  policy allows `main` only; the `release-please` job declares `environment: release`. The token
  action takes the App's Client ID (`client-id`), not its numeric App ID, which it deprecates. They are deliberately **not** repository
  secrets, which any workflow on any branch could read — write access alone would leak the key.
- **Least privilege twice over.** The App is private to `bond-os`, installed on this repository
  only, and holds Contents and Pull requests (read and write) and nothing else. The workflow also
  requests exactly those two permissions when minting each one-hour token, so a token stays
  narrow even if the App later gains more. Issues is deliberately absent; add it to both only if
  release-please demonstrably cannot label its PR without it.
- **No bypass on `main`.** The `main` ruleset requires a pull request and lists no bypass actors —
  not the App, not administrators. release-please never pushes to `main`; it pushes its own
  branch and opens a PR.
- **Release tags are write-once.** A tag ruleset on `refs/tags/v*` lets only the App create them
  and nobody update or delete them, and release immutability is enabled. Pinned versions —
  including `git clone --branch vX.Y.Z` in the Forgejo example — can never move under a consumer.
- **Outputs reach shell steps through `env:` only**, never `${{ }}` inside a `run:` body, and no
  workflow uses `pull_request_target`.

With all of the above, a stolen key can open junk PRs, push non-`main` branches and create a
*new* `v*` release — but cannot land code on `main`, alter an existing release or publish an
image. A forged release is visible on the releases page and missing from `CHANGELOG.md`.

**Key rotation:** yearly, and whenever someone who had access to the key leaves. An App can hold
two keys at once: generate the new key, replace `RELEASE_APP_PRIVATE_KEY` in the `release`
environment, confirm a release run succeeds, then delete the old key from the App. Delete the
downloaded `.pem` once it is stored.

**If the key leaks:** delete the key from the App settings immediately (tokens already minted
expire within the hour), generate a replacement as above, review the repository's recent
branches, pull requests and releases for anything the App did that a release run did not, and
delete any forged release and its tag (an administrator can, despite immutability).

### Repository settings (configured by hand)

- Merge buttons: rebase merging only; squash and merge commits disabled.
- Branch ruleset on `main`, **no bypass actors**: require a pull request (0 approvals — a sole
  maintainer cannot approve their own); allowed merge method rebase; required checks `test`,
  `config-schema`, `nushell-checksum`, `image`, `commitlint`, branches up to date; block force
  pushes and deletion.
- Tag ruleset on `refs/tags/v*`: restrict creation (the release App is the only bypass actor),
  restrict updates and deletion (no bypass actors).
- Release immutability enabled.
- Environment `release`: deployment branches `main` only, no required reviewers, secrets
  `RELEASE_APP_CLIENT_ID` and `RELEASE_APP_PRIVATE_KEY`.
- The GHCR package `nexus-cleanup` is public and linked to this repository.
- The Mend Renovate GitHub App is installed on this repository only.

## Dependency updates

Renovate proposes updates of every pinned external component (`renovate.json`; requirements in
`openspec/specs/nexus-cleanup/distribution/spec.md`). It runs as the **hosted Mend Renovate
App**, a deliberate trade: a third party holds write access, in exchange for no key to rotate and
no workflow to maintain. It cannot land code on `main` — the ruleset has no bypass actors and the
App is not one. Self-hosting under a narrow App, like the release App, was the rejected
alternative; revisit it if the trust trade stops being acceptable.

- **Three pull requests, weekly** (Monday before 9:00, Europe/Warsaw), listed on the Dependency
  Dashboard issue:
  - **Nushell** — every Nushell pin in one PR, committed as `fix(deps)`: it changes what
    operators run, so it belongs in the changelog and leads to a patch release. The pins are the
    `Containerfile`, the `test` job container, the README's unreleased-revision command, the image
    and floor in [Runtime](#runtime), and `NU_VERSION` in the Forgejo template and
    `examples/forgejo/`. They are moved in place, never consolidated — the regex managers in
    `renovate.json` find them by their exact wording, so rewording one of those lines means
    updating its manager, and a local dry run (below) must still find seven.
  - **GitHub Actions** — SHA and `# vX.Y.Z` comment, runners included, majors included, one PR,
    `ci(deps)`.
  - **commitlint** — the CI strings and the hook command in
    [Commits and merging](#commits-and-merging) together, `ci(deps)`. ajv-cli gets its own PR.
- **Nothing merges automatically.** Every update passes the same required checks and is
  rebase-merged by a maintainer. Do not add `automerge`, for any update type.
- **npm releases wait three days**; Nushell does not wait. Its digest can only come from ghcr,
  which gives Renovate no release timestamps, so a wait would hold every Nushell update back
  forever. With no automerge a wait only delays when a PR appears.
- **The image's base is pinned by tag and digest** in the `Containerfile` and the `test` job
  container, so a re-pushed upstream tag cannot change what is built or tested, and a re-run
  `publish` builds the same base. A digest-only refresh is a Nushell update like any other
  (`fix`). Documentation and templates name the version only: they document, they build nothing.
- **Out of the updater's reach**: the tool's own `nexus-cleanup:X.Y.Z` and schema `vX.Y.Z` pins
  (release-please's), `tests/fixtures/`, `openspec/`, and every pin in `nexus-cleanup/templates/`
  and `examples/` other than `NU_VERSION` — those belong to the operators' repositories.
  `renovate.json` replaces the preset's `ignorePaths` and disables the native managers there; do
  not restore the preset's list, which ignores `examples/` and would leave the Forgejo example
  behind its template.

**Merging a Nushell update.** The Forgejo template pins the Nushell tarball by `NU_SHA256`, which
Renovate cannot compute, so the `nushell-checksum` check fails on every version change and prints
the actual checksum. The trusted `repair-nushell-checksum` workflow runs after that failure only
for the same-repository `renovate/nushell` pull request. It verifies the actor, branch, failed
job, one-commit shape and Nushell-only changed-file allowlist; downloads and hashes the exact
release asset; updates the template and `examples/forgejo/`; **amends** the existing commit; and
pushes with an exact-HEAD `--force-with-lease` before dispatching the tests again. The workflow
never merges or approves the PR, and the required checksum check remains the independent gate.
If it refuses the PR or cannot push, perform those same steps manually as the fallback. If the
suite fails in the new image, fix the code on that branch with `fix:` commits, or close the PR
to stay where you are.

**Checking `renovate.json` locally.** The npm proxy configured on development machines may lack
Renovate's dependencies; use the published image instead. Renovate's local platform only sees
files git tracks, so stage a new or changed `renovate.json` first. The version below is the one
this configuration was last checked with; any later release will do.

```bash
docker run --rm -v "$PWD:/repo:ro" -w /repo ghcr.io/renovatebot/renovate:44.186.1 renovate-config-validator --strict
docker run --rm -v "$PWD:/repo:ro" -w /repo -e LOG_LEVEL=debug ghcr.io/renovatebot/renovate:44.186.1 renovate --platform=local --dry-run=extract
```

## Reference Nexus

Response shapes are taken from a local **Nexus 3.96 Community Edition** instance, which is the
source of every fixture under `tests/fixtures/`.

### What the reference instance hosts

48 repositories, of which **37 are proxies** across 9 formats:

| Format | Proxy repos | Components observed |
|---|---|---|
| yum | 16 | plentiful — several repos exceed one page |
| helm | 7 | 1 per repo |
| raw | 5 | 1–6 per repo |
| docker | 3 | 49 across all three |
| maven2 | 1 | **empty** |
| npm | 1 | 100+ |
| nuget | 1 | 100+ |
| pypi | 1 | 82 |
| conan | 1 | **empty** |
| huggingface | 1 | 9 |

An **apt proxy** (`apt-proxy-deb.debian.org`, Debian bookworm) and content for the empty conan
proxy were added specifically to back the `debian` comparator and the unorderable-group case;
see the two rows below.

| Format | Added for fixtures | Content |
|---|---|---|
| apt | `apt-proxy-deb.debian.org` | `hello` 2.10-2 / 2.10-3 / 2.10-5 × amd64 + arm64 = 6 components |
| conan | primed the existing proxy | `zlib` 1.3.1 / 1.2.13 / 1.2.12 |

One **raw hosted** repository is recorded too: `packer-bases`, two files under one dated
directory (`raw-iso`, the other candidate, is empty). Its components have exactly the field shape
of a raw proxy — `name` is the path, `group` the directory, `version` empty — which is the
evidence that hosted raw needs no adapter of its own. It has no multi-directory layout; the dated
layout is tested with the synthetic `raw/path-derived-layout.json` served from a stubbed listing
that declares it hosted.

### Which asset attributes 3.96 actually populates

Every asset carries `downloadUrl, path, id, repository, format, checksum, contentType,
lastModified, lastDownloaded, uploader, uploaderIp, fileSize, blobCreated, blobStoreName,
blobUpdated, blobRef, lastVerified, registryUrl` plus one format-specific map. Note that
`blobRef`, `blobUpdated`, `lastVerified` and `registryUrl` are **not in the published API
documentation** — first-hand evidence for why parsing must ignore unknown fields.

| Format | Attribute map | Carries an architecture? |
|---|---|---|
| docker | `{architecture, os, created, env, history, content_digest, …}` | **yes**, when the cached asset is a single-arch manifest |
| maven2 | `{extension, groupId, artifactId, version}` | no (classifier absent on this data) |
| npm | `{name, version}` | no |
| pypi | `{name, version, platform}` | `platform` present but `"UNKNOWN"` on observed data |
| nuget | `{is_latest_version, is_prerelease}` | no |
| helm | full chart metadata | no |
| raw | `{}` | no |
| huggingface | `{}` | no |
| apt | `{}` — **empty** | **yes, but in the component's `group` field** |
| yum | none | **yes, in the component's `group` field** (`noarch`, `x86_64`) |
| conan | `{}` | no |

**apt and yum both put the architecture in `group`, not in an attribute map.** A cached
`hello_2.10-2_amd64.deb` arrives as `name=hello, version=2.10-2, group=amd64` with
`asset.apt = {}`; an rpm arrives as `name=otopi-java, version=1.8.4-1.el7, group=noarch`.
Since `group` is already part of the retention key, these repositories split by architecture
correctly even before the variant adapter runs — but the adapter must read `group` so the
report *shows* the architecture rather than the implicit variant.

`group` means something different in every other format — the org for huggingface, the
directory for raw, the groupId for maven2 — so reading it as an architecture is an apt/yum
adapter rule, never a general one.

The variant sentinels are `*` (implicit: no architecture dimension) and `multiarch` (covers
every architecture: a docker manifest list or OCI index). `multiarch` is deliberately not
spelled `all`, because in Debian `all` is a real architecture value for arch-independent
packages.

**conan versions embed the recipe revision**: `1.3.1-_#cac0f6daea041b0ccf42934163defb20`. The
`generic` comparator cannot parse that, so conan groups are reported as skipped/unorderable —
correct strict behaviour, and a real corpus for that path.

Docker architecture coverage over the 49 observed components: `amd64` 23, `mips64` 2,
`arm64` 1, `arm` 1, absent 22. It is absent exactly when the cached asset is a manifest list
(`application/vnd.docker.distribution.manifest.list.v2+json`) or an OCI image index
(`application/vnd.oci.image.index.v1+json`) — a multi-architecture index legitimately has no
single architecture.

`raw` components have an **empty `version`** and carry the full path in `name`, so a raw
repository has no version dimension at all.

### Re-recording fixtures

```bash
varlock run -- nu tools/record-fixtures.nu --max-pages 1 apt-proxy-deb.debian.org conan-proxy-conan.io docker-proxy-hub yum-proxy-resources.ovirt.org yum-proxy-archives.fedoraproject.org npm-proxy-npm pypi-proxy nuget.org-proxy helm-jenkins raw-proxy-repo.almalinux.org proxy-hg packer-bases
```

`NEXUS_URL`, `NEXUS_USERNAME` and `NEXUS_PASSWORD` must be set, and should not come from your
shell history. `.env.schema` declares them for varlock, with the reference instance's URL and
user as defaults; put the password in a gitignored `.env.local` or resolve it with `keychain()`,
and prefix the command with `varlock run --`. Exported variables still work, and win over every
varlock file.

Recording is **idempotent**: two runs against an unchanged instance produce byte-identical
files, so `git diff` after a re-record shows exactly what Nexus changed and nothing else. That
property is what makes a Nexus upgrade a five-minute read rather than an investigation, and it
is worth preserving:

- **Identity fields** (`uploader`, `uploaderIp`, `blobStoreName`, `blobRef`) are replaced
  wholesale. `blobRef` matters as much as the rest — it embeds the blob store name and its
  UUID.
- **Volatile fields** (`size`, `lastDownloaded`, `lastVerified`) are normalised to a constant.
  The tool never reads them and they change on their own, so recording them verbatim would
  bury every real change in churn. `lastModified`, `blobCreated` and `blobUpdated` are left
  alone — they are stable per artifact.
- **Credentials** become `REDACTED`, by two different rules. The password is replaced
  wherever it occurs, even inside a longer string: a partial leak is still a leak. The username
  is replaced only as a whole value: Nexus echoes an account name as a field value, and a short
  one is ordinary text — substituting `api` everywhere once turned `pyproject-api` into
  `pyproject-REDACTED` and `api.nuget.org` into `REDACTED.nuget.org`. Do not "harden" the
  username back to substring replacement; `tests/test-fixtures-clean.nu` fails if `REDACTED`
  ever appears inside other text.

If a re-record produces a large diff, read it before committing: a changed response *shape* is
a signal to revisit the variant adapters, not something to accept silently. Re-recording only
some files is fine — they already carry different recording dates. Leave a file at its old
recording when the instance has merely evicted the components a test is built on (the apt
`hello` versions, say) rather than let the corpus shrink; re-prime the proxy first if that file
must move. After any re-record, `nu tests/run-tests.nu` must still pass —
`tests/test-fixtures-clean.nu` is the guard that nothing from the instance leaked in.

Use `--max-pages 1` unless you specifically need paging fixtures: docker components carry the
image's full build history and pages get large fast.

### Never write or print an `http --full` response wholesale

`http get --full` returns `headers.request`, which contains the `Authorization: Basic …`
header — the credentials in recoverable form. Read `.body` and `.status`; never log, save or
echo the whole response record. The recorder writes response bodies only, and
`tests/test-fixture-redaction.nu` guards it.

## Deliberate exceptions and standing decisions

### No Python, no `uv`

The global Python/`uv` convention does not apply here: the tool contains no Python. If the tool,
its tests or its dev tools ever need a helper, write it in Nushell rather than reaching for
another runtime — the image has nothing else in it.

This applies to the tool side of the boundary in [Runtime](#runtime). Maintenance automation is
free to use an established third-party tool; if one of those is ever Python-based, the global
`uv` convention applies to it again (dependencies in `pyproject.toml`, `uv.lock` committed,
`uv sync --locked` in CI).

### Dry run is the default; `--execute` opts in

There is deliberately **no `--dry-run` flag**. The safe mode is the one you get by forgetting a
flag, because the failure mode of this tool is mass deletion. Do not invert this polarity, and
do not let any other flag or environment variable imply `--execute`.

The deletion cap, the refusal of every repository that is neither a proxy nor an explicitly
named, explicitly allowed raw hosted repository, and strict version ordering are the other three
layers of the same guard. Treat them as a set.

### Hosted repositories: raw only, by name only, behind an opt-in

A proxy deletion costs a re-download; a hosted deletion is permanent, because hosted content is
the only copy. Hosted support is therefore as narrow as its one use case — dated build
directories in a raw repository — and each restriction is deliberate:

- **Raw only.** A raw component is a file that nothing else refers to. Every other hosted format
  couples components: docker manifest lists refer to per-platform manifests, maven metadata and
  SNAPSHOT timestamps are rebuilt around files, npm dist-tags point at versions, yum repodata is
  regenerated from what remains. Do not add a format without recorded hosted fixtures and an
  analysis of that coupling; a general opt-in with per-format warnings was rejected, because a
  warning is not a guard.
- **By name only.** `api select-repositories` never lets a pattern select a hosted repository,
  with or without the switch. A pattern's reach grows whenever someone creates a repository; a
  scheduled `raw-*` run must not start pruning a hosted repository created next year.
- **Opt-in, separate from `--execute`.** `--allow-hosted` widens what can be *selected*;
  `--execute` alone decides whether anything is *deleted*. Because selection is what a
  configuration file is for, `allow-hosted` is a file key — unlike `execute`. Never let it imply
  `--execute`.
- **No mandatory cap.** A hosted deletion already takes the switch, the name, a path pattern and
  `--execute`. A mandatory number tends to be set high to silence the error, guarding nothing
  while looking like a guard. The cap stays available, the README's hosted example sets it, and
  `--require-cap` covers pipelines. Revisit if a hosted run ever deletes more than its operator
  expected.
- **No path pattern means a diagnostic, not a refusal.** Without `--from-path` every raw
  component is a group of one and nothing is deleted. The run proceeds, so a dry run stays a
  harmless inventory, and says so on stderr per repository; the report and exit code are
  untouched.
- **Partial deletion is reported, not prevented.** Nexus has no transaction across components.
  Failed files stay, carry their error in the report and make the run exit 1; the next run
  retries them. Do not add pre-checks that pretend to make a directory atomic.

### No Nexus version gating

Nothing reads the Nexus version or branches on it. Support for older instances comes from
tolerant parsing: unknown fields ignored, every documented field treated as possibly absent,
and the variant layer falling back from format attribute to filename to implicit variant.

Concretely: send no page-size parameter (since Nexus 3.74.0 the Components API fixes it at 100
and honours none) and page purely on the continuation token. Version-detection code rots — a
branch written for 3.96 keeps firing on 4.x.

### No Community Edition quota awareness

Community Edition currently caps a deployment at 40,000 components and 100,000 requests per
day and blocks new uploads above them, which makes this tool one way back under the ceiling.
The tool models none of it: no usage endpoint, no headroom reporting, no self-throttling.

Those numbers are Sonatype policy rather than API behaviour and have already moved once (they
were 100,000 and 200,000 before 3.87.0). Baking them in dates the tool and makes it wrong on
Pro, where neither limit exists. The report already carries the component counts an operator
needs to answer the headroom question.

### Docker variants come from the asset attribute, and an index means "all"

Nexus 3.96 populates `assets[].docker.architecture` directly on the Components API — an
earlier assumption that it was reachable only through the Registry v2 API was wrong, and was
corrected against the reference instance.

Three cases: a single-architecture manifest yields that architecture; a manifest list or OCI
image index yields the **all-architectures** variant; anything else yields the implicit
variant. Keep the all-architectures variant distinct from the implicit one — collapsing them
would make "covers every architecture" look identical to "this format has no architecture
dimension".

### Scope is part of the retention key, and its rule is per-format

A repository can hold the same package name and architecture for several distribution
releases or repository sections, and **nothing in the component metadata says so** — only the
asset path does. The retention key is therefore
`(repository, scope, group, name, variant)`.

- **yum** → the asset's directory. Separates `/releases/44/…` from `/updates/44/…` and one
  EPEL version from another, with no heuristic and no architecture-name list to maintain.
- **apt** → the repository's configured `apt.distribution`.
- **everything else** → one implicit scope.
- `--scope-from-path <regex>` overrides the rule everywhere.

**Do not apply directory scoping to every format.** A maven-style layout puts the version in
the directory, so directory scope would give every version its own group and silently retain
everything — cleanup that appears to run and deletes nothing.

Measured on `fedora-current-proxy` (12,423 components): directory scoping still frees 5,117
components at `--keep 1` versus 6,552 unscoped, while protecting 1,435 that would otherwise be
deleted across the releases/updates boundary.

### Do not try to read apt `dists` metadata

It has been tried and it does not work here. Nushell has **no decompression command of any
kind**, and Debian serves `Packages` only as `.gz`/`.xz` — the uncompressed form 404s both
upstream and through Nexus. The uncompressed `Release` file lists only the suite name,
architectures and index checksums, never package-to-version mappings. Parsing indexes would
mean shelling out to `gzip`/`xz`, which the no-external-binaries rule forbids.

It is also nearly unnecessary: `apt.distribution` pins a proxy to one suite and clients only
learn pool paths from that suite's index. The residual risk is that `enforceDistribution`
defaults to false, so a client that requests another suite's pool path directly can leave
foreign-suite files in the cache that the tool cannot distinguish. Documented in `README.md`;
mitigated by the dry-run default, `--keep` and the deletion cap.

### The keep count is checked before the ordering

A group with `N` or fewer components is retained without being ordered at all. Do not reorder
these checks: `raw` components carry an empty `version`, so ordering first would report every
one of them as "skipped: unorderable" while deleting nothing, drowning the groups that matter.

### `--from-path`: unmatched components are decided before grouping

With a path pattern, a component the pattern does not match is emitted as `keep` /
`outside-pattern` *before* grouping, in `policy plan`. It never enters a group, so no keep count,
ordering outcome or multi-variant rule can reach it. This is the guarantee operators rely on —
"the version directories must not be touched" — so keep it structural. Do not move it into a
condition inside the decision logic, and do not let unmatched components fall back to their
metadata key: an operator who wrote a pattern expects it to be the whole rule.

### Distinct-version ranking applies only to path-derived groups

In a path-derived group the unit of retention is a distinct version: a directory is one item
however many files it holds, and many files sharing one version is expected. In an ordinary group
two components with the same version still mean `group-ambiguous`. Do not relax that globally —
there, a shared version signals something the tool does not understand. Two *distinct* version
strings comparing equal (`1.0` / `1.0.0`) are ambiguous in both kinds of group.

### `date` is never chosen by default

`version scheme-for-format` never returns `date`, for any format including `raw`. Eight-digit
directory names are too easy to mistake for dates; selection must be explicit
(`--version-scheme date`). Calendar validation uses `into datetime --format "%Y%m%d"` — no
external binary — and an impossible date makes its group unorderable rather than guessed.

### The image declares a numeric `USER 1000:1000`, and `/work` stays owner-writable only

The base image already runs as `nushell` (uid 1000). The `Containerfile` declares that user
again, in numeric form, for two reasons:

- **Kubernetes cannot verify a named user.** With `runAsNonRoot: true`, which the "restricted"
  Pod Security Standard requires, the kubelet refuses to start a pod whose image user is a name.
  It would need an explicit `runAsUser`. A numeric user is admitted with no extra configuration.
- **An inherited user belongs to upstream.** A Nushell image that changed or dropped its user
  would silently change ours.

Do not remove the line, and do not replace it with the name.

The tool needs no root and no writable path of its own. It runs under any uid, including
OpenShift's arbitrary uids with gid 0, on a read-only root filesystem with no capabilities.
The smoke script checks this. Workspace ownership under rootless runtimes is a runtime flag,
not an image property, and the README documents it: `--userns=keep-id` *together with*
`--user "$(id -u):$(id -g)"` for rootless Podman, and `--user 0:0` for rootless Docker.
`keep-id` alone runs the image's uid 1000. It passes only for a caller who happens to be
uid 1000, so do not test it that way.

`/work` is deliberately **not** made group-0-writable, the usual OpenShift pattern. That would
need either a `RUN chmod`, which brings back QEMU for `arm64` and `arm/v7`, or a copied-in
placeholder, which breaks "`/work` is empty". It would buy nothing: no CI executor uses `/work`
as its job directory, and every runtime that does use `/work` mounts a workspace over it.

### A configuration file can never ask for deletion

`--config` reads a run's settings from YAML, but `execute` is refused as a key whatever its
value, and nothing else in a file implies it. A scheduled job must not start deleting because
someone edited a file in a repository. `password` is refused too, and so is a `url` carrying
credentials: they belong in `NEXUS_PASSWORD` or a secret store. Do not add an `execute` key,
an "allow execute" key, or any key that switches the run mode.

**The one exception is `disabled`**, and it is deliberate: `disabled: true` stops the run before
its first request, so the key can only make a run do *less*. That is the whole of the reasoning
— it does not license a key that enables, widens or resumes anything. It is named for what it
stops, never `enabled`, so it cannot be read as permission beside the refused `execute`. It has
no flag, and nothing overrides it: a command line that wanted to skip a file would not run it.
A disabled file is still validated in full, environment and flags included, so it cannot come
back broken; the branch sits in `cleanup run`, after `config resolve`, not in either of them.

### Configuration files: how they are read and layered

- **Always parsed as YAML** (`open --raw | from yaml`), never by extension. Plain `open` would
  pick a different parser per extension and fail confusingly on an unknown one.
- **Strict.** Unknown keys and wrong types are usage errors naming the file and the key. A typo
  that silently fell back to `keep: 1` would be the most destructive outcome available.
- **Defaults live only in `config resolve`.** `def main` declares its flags without defaults, so
  a flag the operator did not pass arrives as `null` and the file can supply the value. Giving a
  flag a default again would silently override every file. State the default in the flag's
  comment instead, for `--help`.
- **Layering:** flag > file > default; for `url` and `username`, flag > environment > file.
- **The selection is one unit.** Names or a pattern on the command line replace the file's
  `repositories` and `pattern` together, never per key.
- **One key table** (`CONFIG_KEYS` in `config.nu`) drives mapping, type checks, the schema and
  the README table. Add a key there, never in three places. A row may have no flag
  (`flag: false`, shown as `—` in the README): its value comes from the file or its default,
  never from the command line. `disabled` is the only such row.

### `--require-cap` is a flag, never a file key

It makes a run with no `max-deletions` or `max-deletion-share` a usage error, dry runs
included, so a file missing its cap fails the nightly dry run rather than at execution. The
guard belongs to the pipeline that passes it, so a file cannot set it.

### The configuration schema is generated, versioned by tag, and looser than the tool

`schema/config.schema.json` is written by `tools/generate-config-schema.nu` from the key table
and never edited by hand; `tests/test-config-schema.nu` fails when the two differ. The tool
never reads it — Nushell has no JSON Schema validator — so the tool's own checks are the
authority. Where the schema cannot state a rule exactly (whether a regex compiles, every
spelling `into duration` accepts), it must be **looser** than the tool, never stricter: a schema
that flags working files teaches operators to ignore it.

It is referenced by a URL pinned to a release tag and is deliberately not submitted to
SchemaStore, which serves one floating schema — the `latest` problem again. It is not copied
into the image either: nothing there reads it. Example files pin it inside release-please
block markers, and their paths are listed as `generic` extra-files, so a release moves the pin.

### Generated pipelines loop over a directory through one script

Every pipeline `init` writes calls `ci/run-configs.sh` (from
`nexus-cleanup/templates/common/ci/`), which runs the tool once per `*.yaml` file in `configs/`,
keeps going past a failing file, and ends with the first exit code other than 0 and 4, else 4,
else 0. Adding a configuration needs no pipeline edit, and the loop is tested once
(`tests/test-run-configs.nu`) rather than in four CI dialects. It is POSIX `sh`, invoked as
`sh ci/run-configs.sh` so that no executable bit is needed — `save` cannot set one. It is glue,
not a tool feature: one file stays one run, and the tool has no multi-run mode.

### `init`: the templates are the single source of the examples

- **Templates, not code.** Each template under `nexus-cleanup/templates/` is a whole file stored
  at the path it is written to. Rendering replaces `{{version}}`, `{{image}}` and
  `{{schema_url}}` and nothing else — no conditionals, no loops — so a template reads as the file
  it becomes. Placeholders have no spaces inside the braces; Forgejo's own `${{ … }}`
  expressions pass through untouched. Do not add a template language.
- **`examples/<system>/` is generated.** `tools/render-examples.nu` writes each tree as
  `init --ci <system> --editor vscode --editor intellij --env varlock` would at `VERSION`, and
  `tests/test-examples.nu` fails when a committed file differs by one byte or a file is extra or
  missing. Change a template and re-render; never edit an example tree. `examples/configs/` is
  the hand-written gallery and stays outside this.
- **The renderer always writes release markers; `init` never does.** Markers mean nothing outside
  this repository. The renderer marks every template line holding a placeholder: inline in the
  file's comment syntax, except the modeline, which must stay one URL and is wrapped in
  `x-release-please-start-version` / `x-release-please-end` lines. Every marked example file is a
  `generic` extra-file in `release-please-config.json`, which the test also enforces. Its
  emulation of the updater was checked once against release-please 17.11.2's own `Generic`
  updater. That updater moves only the **first** X.Y.Z on each marked line, inline or inside a
  block, so a marked line — in an example or in the README — holds exactly one pin.
- **The example configuration is a disabled reference, and it selects `replace-me`.** Operators
  copy it rather than edit it, so it can stay beside real files and `init --skip-existing` can
  restore it without harm. It selects a repository that cannot exist and sets a deletion cap, so a
  copy that keeps the placeholder fails its dry run naming it (exit 3). A placeholder pattern would
  match nothing and exit 0, and without the cap `--require-cap` would stop it first with a usage
  error that does not say the file was never edited.
- **`run-configs.sh` has no guard for a repository whose files are all disabled.** Such a repository
  passes doing nothing, and the tool says so on stderr for each file. A guard would turn the
  pipeline red whenever every file is paused, and pausing must stay simple. The first run still
  fails on the placeholder or missing `NEXUS_URL`, because `config resolve` runs before the
  disabled check. This trade was chosen, so do not add the guard as a fix.
- **`init` writes no `AGENTS.md` or `README.md`.** The generated repository belongs to its
  operators; its pipeline header is its documentation. It never merges into an existing file
  either: `--force` overwrites exactly the files `init` writes and nothing else.
- **`templates/env/varlock/.gitignore` and its copies in `examples/<system>/` are live
  `.gitignore` files in this repository**, by design. They ignore only varlock value files in
  their own directories, which also keeps a value file made while checking an example out of a
  commit here. Storing the template as `gitignore` and renaming it on write was rejected: it
  would break "a template is stored at the path it is written to" and give `init` and the
  renderer their first special case. Do not rename it.
- **`--only` filters the selection; it never adds to it.** `--ci` stays required and the selection
  flags keep describing the whole repository. One flag per group was rejected: a fresh
  `init --ci gitlab` must still write the base files, so that model needs implied groups. A group
  the selection leaves empty is a usage error, not a run that writes nothing and exits 0.
- **Groups follow what is safe to overwrite, not what a file is about.** The pipeline is the one
  file every operator edits, so `run-configs.sh` is the separate `runner` group even though the
  pipeline calls it. Merging them would make refreshing the script overwrite the operator's URL.
- **`--skip-existing` was chosen over an `extend` subcommand.** `extend` would mainly infer `--ci`,
  and both Jenkins variants write `Jenkinsfile`, so it cannot.
- **The check option is `--check`, never `--dry-run`.** The tool records that it has no `--dry-run`
  flag, and the word on a subcommand would invite a "fix". It exits 0 whatever it finds: exit 2 is
  the operator's arguments or environment, and a repository differing from its templates is normal.
  `--check` and a write share one decision per file (`decide` in `scaffold.nu`), so the report
  cannot drift from what a run does. It has no line-by-line diff: Nushell has no diff command, and a
  diff would mix the operator's edits with the release's changes anyway.
- **`init` warns about stale pins and does not refuse.** Mixed pins work and `upgrade` fixes them in
  one step. The warning reuses `upgrade`'s pin moving, so there is one definition of a pin.
- **`init` and `upgrade` parse their own arguments** (`def --wrapped`, `scaffold init-args`,
  `scaffold upgrade-args`). Nushell keeps only the last of a repeated flag, and `--editor`, `--env`
  and `--only` repeat; and it exits 1 on an unknown flag, where `init --execute` and
  `upgrade --execute` must exit with the usage code. Every failure of either, a filesystem error
  included, exits 2: each is the operator's arguments or environment, never Nexus.
- **A repository named `init` or `upgrade` cannot be given positionally** — it selects the
  subcommand. It stays reachable through `--pattern` or a configuration file's `repositories`.
- **`upgrade` moves pins, nothing else, and is a subcommand rather than a README script.** It
  reads only the files `init` writes plus `configs/*.yaml|yml`, moves image pins (keeping `X.Y`
  or `X.Y.Z` precision), the Forgejo release tag, schema addresses and — for the x86_64 binary
  only — Forgejo's Nushell, and replaces a digest pin by the tag with a warning rather than
  looking a digest up: one fetched for a tag is only as trustworthy as the tag. An inline
  `nu -c` script in the README was written first and dropped: forty lines to copy, no single
  quotes allowed, and no test. Keep it in the module, where the suite runs it.

### Report fields are only ever appended

CSV consumers address columns by position. A new record field goes at the end of `FIELDS`,
never in the middle. `path` was appended for this reason.

### Strict version ordering never falls back

A group whose versions cannot all be parsed by the selected comparator, or in which two
distinct components compare equal, is skipped whole and reported. Do not add a timestamp,
API-order or lexicographic fallback: a confident wrong ordering deletes the wrong artifact,
which is the one outcome the design exists to prevent.

## Planning

Planning artifacts live in `openspec/`. Behaviour changes go through OpenSpec — revise the
specs before the code, not after.
