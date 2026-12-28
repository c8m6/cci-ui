# CI and publishing containers with GitHub Actions

The [ci.yml](../.github/workflows/ci.yml) workflow runs lightweight checks on
pushes and pull requests. The [codeql.yml](../.github/workflows/codeql.yml)
workflow analyzes Ruby on `main` pushes and manual runs. The
[docker-publish.yml](../.github/workflows/docker-publish.yml)
workflow builds the shared image for **web and indexer** from the root Dockerfile
only after an explicit manual dispatch on `main` or creation of a dedicated
`release-requests/` branch pointing to the current `main` commit. PostgreSQL and Consul use their
official images and do not require a custom build.

## Manual dependency update report

Open **Actions → Check dependency updates → Run workflow** and select `all`,
`ruby`, `docker` or `actions`. This workflow has no push, pull-request or
scheduled trigger. It uses one Ubuntu job with a 20-minute limit and a read-only
GitHub token. No additional credentials or external bot installation are needed
for the project's public dependencies.

The report appears in the job summary and in a Markdown/JSON artifact retained
for 14 days. It includes the scanned revision, current dependency versions and
constraints, candidate versions/references, separate major-update candidates,
and skipped or unsuccessful lookups. An incomplete lookup fails the job while
retaining the available report; it must not be interpreted as “everything is
up to date.” Repeated manual runs for the same ref and scope replace older runs.

The implementation uses [Renovate 44.143.0](https://github.com/renovatebot/renovate/releases/tag/44.143.0),
an AGPL-3.0-or-later development tool, through its npm CLI in
[local lookup mode](https://docs.renovatebot.com/modules/platform/local/).
Renovate is not added to the application image or Ruby dependencies. The local
platform is experimental; the report renderer relies on that pinned version's
structured `packageFiles with updates` debug record. Tool upgrades must verify
this record and the renderer tests before integration.

Only copies of the root `Gemfile`, `Gemfile.lock`, `Dockerfile` and workflow
YAML files enter the lookup directory. Ruby lookup uses Renovate's Bundler
manager, including the available lockfile information; it is not a complete
security audit of every transitive dependency. Docker lookup covers the root
application base image, not Compose services, installed OS packages or every
possible registry tag. Constraints and Renovate's versioning rules affect the
candidates shown. Registry/API limits can make a report incomplete.

The workflow does not evaluate the application Gemfile with Bundler, install
application gems, regenerate lockfiles, build or pull application images,
commit changes, open PRs or publish releases. Renovate fetches public registry
and GitHub metadata only; application scripts are disabled. Raw lookup logs and
configuration are excluded from the downloadable report.

Review candidates before approving an update. Adopt each approved update on a
separate branch, run the relevant application and security checks, and use the
normal PR and release process. A candidate's presence does not establish
compatibility or safety. This task is a version lookup, not a vulnerability scan.

## Set up GitHub and Docker Hub

The project publishes the public [c8m6/cci-ui](https://hub.docker.com/r/c8m6/cci-ui)
image. For a fork, create a repository in your Docker Hub namespace. Configure the
following in GitHub under Settings → Secrets and variables → Actions:

| Type | Name | Example / contents |
| --- | --- | --- |
| Repository variable | `DOCKERHUB_USERNAME` | Docker Hub username associated with the token |
| Repository variable | `DOCKERHUB_IMAGE` | `c8m6/cci-ui`, without a tag or URL scheme |
| Repository secret | `DOCKERHUB_TOKEN` | Docker Hub access token with write permission for this repository |

The target is configurable; the GitHub repository name does not have to match
the Docker Hub namespace. Builds require no production data, Consul tokens,
or area encryption keys. The repository operator must supply the registry
credentials for release publication only. Pushes, pull requests and manual
validation do not require Docker Hub credentials. Adding the workflows alone
does not upload anything locally.

## Triggers, changes, and tags

- Push to `main`, `dev`, or `development`: run one Ubuntu/Ruby 3.4 CI job with
  direct Rails tests, RuboCop, Brakeman and bundler-audit. Rails uses isolated
  PostgreSQL 17 and Consul 1.22 service containers. Feature-branch pushes do
  not start this workflow; open a pull request to validate them.
- Pull request: run the same lightweight checks against the merge result.
- Push to `main`: also run repository-managed CodeQL Advanced Setup for Ruby.
  CodeQL does not run on pull requests or a recurring schedule. It can also be
  started manually from **Actions → CodeQL → Run workflow**.
- **Actions → Container release → Run workflow** on `main`: enter a new
  version tag (`vMAJOR.MINOR.PATCH` or `-alpha.N`, `-beta.N`, `-rc.N`).
  `dry_run` defaults to **true**: build, scan and integration-test without
  creating a tag, release or publishing any image.
- Set `dry_run` to **false** only after reviewing the dry-run results. The
  same full gates run again; only after they pass does the workflow create
  the tag at the validated `main` SHA, push `DOCKERHUB_IMAGE:<tag>` to
  Docker Hub, additionally update `DOCKERHUB_IMAGE:latest` for stable tags,
  and publish the GitHub release with git-cliff notes.
- An explicitly requested connector-driven run creates a new branch at the
  **current `main` SHA**, using `release-requests/dry-run/<tag>/<nonce>` for
  validation or `release-requests/publish/<tag>/<nonce>` for publication.
  The nonce is 8–32 lowercase hexadecimal characters and makes retries unique.
  Creating the branch triggers this same workflow through GitHub's `create`
  event; the branch is never merged, checked out as independent release code,
  or deployed. A publication request should follow a successful dry-run.
  The workflow rejects non-branch events, invalid names, stale requests,
  changed refs, invalid tags and pre-existing release tags.
- Manually created tags and GitHub releases **do not** trigger container
  publication. Publishing happens only through this workflow.

There are no path exclusions, so documentation-only changes receive the normal
lightweight checks. Feature-branch updates with an open pull request run through
`pull_request`. An integration branch that is itself the source of an open pull
request can trigger both a push and pull-request check. Obsolete runs for the
same branch or pull request are cancelled. The release workflow has
separate concurrency and does not cancel an in-progress publication. No
heavyweight workflow is scheduled. Dependabot alerts, Secret Scanning and
private vulnerability reporting remain separate security settings.

BuildKit uses a GitHub Actions cache for unchanged layers in full validation.
The multi-stage Dockerfile builds gems, runs RuboCop and compiles assets in a
build stage. The final stage starts from the same Ruby slim base and copies
the application, compiled assets and runtime gems. Compilers, development
headers and the `build` gem group (RuboCop) are excluded. PostgreSQL, libffi
and zlib runtime libraries remain available to native extensions. The build
stage can be inspected with `docker build --target build -t cci-ui:build .`.
The RuboCop Rake task is registered only when its gem group is available;
database preparation and other Rails tasks work in the runtime image.

Both stages remove the base image's separate default JSON implementation
while retaining the locked, patched gem. The final image verifies JSON in
plain and bundled Ruby, native library loading, absence of build packages
and execution as `certui` (UID 10001). These checks run after the OS refresh.
The existing Ruby 4 container smoke workflow also builds this final stage
and checks production HTTP startup. Package removal reduces image contents;
it does not patch the deployment host's kernel or eliminate every upstream
distribution advisory. Compare immutable images using the same Trivy database.

The Dockerfile sets
version, revision, build time, and OCI metadata after dependency installation,
RuboCop, and asset compilation. Changing release metadata alone therefore reuses
those expensive layers while still updating the final image metadata.

Every release attempt passes its unique GitHub Actions run ID and attempt number
as `OS_PACKAGE_REFRESH`. The final Docker image refreshes Debian package indexes and
upgrades available OS packages in a separate late layer, avoiding cached APT security
updates while retaining the expensive Bundler and asset build layers. Trivy continues
to block publication when the resulting image contains fixable HIGH or CRITICAL issues.
For local security validation, supply a new `OS_PACKAGE_REFRESH` build argument to
force this step to execute instead of reusing its cached layer.

After the refresh, the runtime stage purges the unused `mount` and `login`
packages without removing their shared dependencies or Debian Essential
packages. It then strips SUID/SGID bits from regular files. This order prevents
package updates from restoring privileged executables. The final-image test
rejects either package and any remaining SUID/SGID files under `/usr`.
Debian marks `login` as `Protected`, so APT requires its explicit removal
override. Before using that override, the build checks a simulated removal
plan and fails unless it contains exactly `login` and `mount`. It does not
autoremove shared dependencies, remove `login.defs` or bypass dependency checks.

All shipped Compose configurations drop Linux capabilities and enable
`no-new-privileges` for CCI-UI application containers. Image tests and the
production smoke check also verify the effective runtime policy with
`ruby test/container_privileges.rb`. This runtime restriction must be supplied
by the orchestrator; the image alone cannot set it. Direct Docker invocations
should include `--cap-drop ALL --security-opt no-new-privileges:true`.
These restrictions retain the `certui` identity, normal network access and
the existing writable application/data directories. Docker and the host still
provide volume mounts; CCI-UI does not mount filesystems or switch Unix users.
Package findings can remain on shared libraries even after an unused executable
is removed. Privilege restrictions reduce exposure without suppressing findings.

Each published release creates `DOCKERHUB_IMAGE:<release tag>`. A successful
**stable** release (a version tag without `-alpha`, `-beta` or `-rc`)
additionally updates the mutable `DOCKERHUB_IMAGE:latest` alias using the
**same tested local image**, without rebuilding. Prereleases never update
`latest`; dry-runs publish neither tag. Both stable tags refer to the same
image digest. If pushing the `latest` alias fails after the version-tagged
image was pushed, the job fails and requires explicit reconciliation of the
partially published release.

No extra branch or SHA aliases are generated. The release tag must also be a
valid Docker tag; incompatible names (for example, names containing `/`) fail
publishing instead of being renamed. Use a version tag or image digest for
reproducible deployments; `latest` moves forward with each successful stable
release and should not be used for reproducible production rollouts. The image
is built for `linux/amd64` on the GitHub Ubuntu runner.

The release tag is the authoritative application version. The workflow passes
it to the image as `APP_VERSION`, resolves `APP_REVISION` from the checked-out
tag and records one UTC `APP_BUILD_TIME`. The same values populate standard
OCI image labels. Local and non-release builds use `development` as the
version. At runtime, web and indexer log all three values once in the structured
`CCI-UI started` event. The sidebar displays only the version. Generated
GitHub release notes use [cliff.toml](../cliff.toml) and Conventional Commit
subjects from after the previous release tag through the published tag. The
release-note job checks out the tagged revision with the complete Git history
and tags, then updates the release using the repository `GITHUB_TOKEN`.

The intended release sequence is:

```text
develop on dev
→ create logical Conventional Commits
→ merge dev into main
→ dispatch on main with dry_run=true OR create a dry-run release-request branch
→ review build, integration tests, Brakeman, dependency audit and Trivy
→ dispatch on main with dry_run=false OR create a publish release-request branch
→ repeat gates, validate main SHA and unused tag
→ create exact tag → push tested versioned image to Docker Hub
→ for stable versions, update latest from the same tested image
→ generate git-cliff notes → publish GitHub release
```

For a connector-triggered run, create a **new branch** pointing exactly at the
current `main` commit, without adding a commit. Example names are
`release-requests/dry-run/v1.1.4/2026112401` and
`release-requests/publish/v1.1.4/2026112402`. The GitHub App must be permitted
to create refs in this repository, and the `create` event must be enabled.
Branch creation is an explicit release request: never create a publish branch
without the repository owner's authorization. Creating ordinary branches, tags,
PRs, or releases does not publish images. A pending or failed dry-run does not
grant publication approval. Use a new nonce for each retry. For automation-triggered
runs, verify the resulting Actions run rather than assuming that a created ref
necessarily triggered execution.

No production host is contacted or redeployed; the workflow publishes an image
to Docker Hub. Update production Compose to the new image tag separately.
If Docker Hub push or GitHub release creation fails **after tag creation**, a
tag may remain without a published release. Diagnose and explicitly reconcile
that partial publication before attempting another version; existing tags are
rejected, not overwritten. Never silently force-move a release tag.


`feat`, `fix`, `perf`, and meaningful `refactor` commits appear under **New
Features**, **Bug Fixes**, **Performance**, and **Improvements**. Useful scopes
are retained. Merge commits, non-Conventional commits, and commits using
`docs`, `test`, `chore`, `ci`, `build`, or `style` are omitted. There is no
manually maintained changelog or second version source.

Release notes are generated by git-cliff after the tested image is pushed
and before GitHub release creation. No published-release event triggers a
second build. Release publishing uses `contents: write` in the manual
workflow job; SARIF upload retains `security-events: write`.


Before publishing, the built image is tested against PostgreSQL and Consul
using the isolated [compose.ci.yml](../compose.ci.yml) configuration
(`db:prepare test`). Failures prevent publishing; test services are removed
even on failure. The final push tags and pushes the exact local image that passed
tests and security checks. It does not rebuild the image before publishing.

The actions follow Docker's official
[Test before push](https://docs.docker.com/build/ci/github-actions/test-before-push/)
workflow. Event and tag filter behavior is described in the
[GitHub workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax).

## Deploy a published image

Select an existing tag from [GitHub Releases](https://github.com/c8m6/cci-ui/releases)
and the [Docker Hub tag list](https://hub.docker.com/r/c8m6/cci-ui/tags). Replace
`<release tag>` below with that exact tag. The release may be marked as a prerelease.
Set the image alongside the protected production YAML configuration, either
through a Compose infrastructure variable:

```dotenv
CCI_IMAGE=c8m6/cci-ui:<release tag>
```

```console
docker compose --env-file .env.production -f compose.production.yml pull web indexer migrate
docker compose --env-file .env.production -f compose.production.yml up -d --no-build --wait
```

Web, indexer and the migration job use `CCI_IMAGE`; without this variable, local builds using
`cci-ui:local` remain available. For private Docker Hub repositories, log in
on the deployment host first. The one-shot migration job must succeed before
web and indexer start. Web startup never runs migrations. For controlled release
updates with existing replicas, follow the
[deployment ordering](installation.md#deploying-multiple-web-replicas).
The indexer retries failed indexing passes.

To run the image integration test locally without Docker Hub credentials:

```console
docker build -t cci-ui:ci .
docker compose -f compose.ci.yml up --wait db consul
docker compose -f compose.ci.yml run --rm app ruby bin/rails db:prepare test
docker compose -f compose.ci.yml down --volumes
```

The Dockerfile runs `bundle exec rubocop --force-exclusion` before asset
compilation. This includes the `rubocop-rake` plugin and blocks image builds on
lint failures. The same check runs in lightweight CI.

## Security validation

Push and pull-request CI runs direct Rails tests, RuboCop, Brakeman and
bundler-audit on Ubuntu with Ruby 3.4. It does not build the application image,
run Compose image tests or Trivy, access Docker Hub, or upload security reports.
Dry-run and release validation each build one application image, run Brakeman and
bundler-audit once, scan that exact image with Trivy, and test that image with
PostgreSQL and Consul using [compose.ci.yml](../compose.ci.yml). The Ruby
scanners use the committed `Gemfile.lock` through Bundler on the runner.

| Tool | Scope | Blocking findings |
| --- | --- | --- |
| Brakeman | Rails application source | High- and medium-confidence warnings (`--confidence-level 2`), and scanner errors |
| bundler-audit | Locked Ruby dependencies against a freshly updated ruby-advisory-db | Any known applicable vulnerability or insecure gem source, and scanner/update errors |
| Trivy | OS packages and application libraries in the actual application image | Fixable HIGH or CRITICAL vulnerabilities, and scanner errors |

Brakeman confidence measures the reliability of a warning, not its severity.
Low-confidence warnings are outside this initial gate. Trivy retains all
severities and unfixed vulnerabilities in its JSON, SARIF, and human-readable
report. The blocking check uses `jq` to select entries with a nonempty fixed
version and converts that derived JSON with the narrower severity policy,
so it does not perform a second image scan. Secret and configuration scanning
are not enabled in Trivy. bundler-audit covers the complete lockfile, including
development tools, while Trivy additionally inspects OS packages and application
library manifests in the built image.

Full validation logs include human-readable findings. bundler-audit checks the
lockfile once. Its separate display step formats the saved JSON report,
including after a failing scan, without running another dependency check. The
`security-reports` Actions artifact
retains Brakeman JSON/SARIF, bundler-audit JSON, and Trivy JSON/SARIF for 14 days,
even when a security gate fails. Brakeman and Trivy SARIF are also uploaded to
GitHub **Security → Code scanning** only for manual/release validation.
bundler-audit does not provide native SARIF. The upload action does not run
CodeQL. Repository-managed CodeQL Advanced Setup uses the standard security
query suite to scan Ruby on `main` pushes and manual requests. It has no
pull-request or scheduled trigger. The README badge points to this repository's
CodeQL workflow. Dependabot alerts, Secret Scanning and private vulnerability
reporting remain separate repository settings.

Lightweight CI requests only `contents: read`. CodeQL requests `contents: read`
and `security-events: write` in its analysis job. The full-validation application
job also requests `security-events: write` for SARIF uploads; the release-notes
job alone requests `contents: write`. Checkout does not persist credentials.
Docker Hub secrets are referenced only in release publication steps. There is no
`pull_request_target` workflow, personal access token, or external scanning
service. Advisory databases are downloaded, but application images and source
are not sent to a scanning service. Full-validation reports are uploaded to
GitHub only on manual or release runs.

A failed build, test, scanner, security gate, or required report step prevents
release publication. Tests and independent scans still run after another scan
fails, and test services are always removed. The exact tested image is tagged
and pushed without rebuilding. Release-note generation is part of the manual release job, after publishing the tested image.

### Run security checks locally

With Ruby 3.4, Git, and `jq` installed, run from the repository root:

```console
bundle install
mkdir -p tmp/security/sarif
bundle exec brakeman --no-pager --confidence-level 2 --output /dev/stdout --output tmp/security/brakeman.json --output tmp/security/sarif/brakeman.sarif
bundle exec bundler-audit update
bundle exec bundler-audit check --format json --output tmp/security/bundler-audit.json
jq . tmp/security/bundler-audit.json

docker build --pull --build-arg OS_PACKAGE_REFRESH="$(date -u +%s)" -t cci-ui:ci .
trivy image --timeout 30m --scanners vuln --pkg-types os,library --format json --output tmp/security/trivy.json cci-ui:ci
trivy convert --format sarif --output tmp/security/sarif/trivy.sarif tmp/security/trivy.json
trivy convert --format table tmp/security/trivy.json
jq '.Results |= map(if .Vulnerabilities then .Vulnerabilities |= map(select(.FixedVersion != null and .FixedVersion != "")) else . end)' tmp/security/trivy.json > tmp/security/trivy-fixable.json
trivy convert --format table --severity HIGH,CRITICAL --exit-code 1 tmp/security/trivy-fixable.json
```

Use Trivy 0.74.0 to match CI. Install it from the
[official releases](https://github.com/aquasecurity/trivy/releases/tag/v0.74.0)
and verify the release checksum. CI pins the official Trivy action to its
v0.36.0 commit and explicitly selects the scanner version. These releases
postdate the [March 2026 supply-chain incident](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23).
Review provenance when updating the pins. The bundled JRuby archive in
`concurrent-ruby` also triggers the Java database download. Allow time for the
initial database downloads rather than disabling library analysis. If the default
mirror is unavailable, the official alternate Java database is
`--java-db-repository ghcr.io/aquasecurity/trivy-java-db:1`.
Run the PostgreSQL/Consul test commands above against that same `cci-ui:ci` image. RuboCop runs during the image build.

The image excludes Bundler's development/test groups. Run the Ruby scanners in
a development Ruby environment with those groups enabled, rather than expecting
the scanner executables in the production image. This also keeps Brakeman out of
the distributed image: its [Public Use License](https://github.com/presidentbeef/brakeman/blob/main/LICENSE.md)
permits analyzing one's own software but restricts commercial redistribution.
Brakeman is separate analysis tooling and is not loaded into CCI-UI. Do not assume
its license permits bundling it in a redistributed product. bundler-audit is
GPL-3.0-or-later and Trivy/the Trivy action are Apache-2.0. Neither changes the
project's AGPL-3.0-or-later license. Preserve upstream notices and review licensing
and known vulnerabilities whenever dependencies are added or updated.

### Review findings and suppressions

For each finding, record whether it concerns project code, a Ruby dependency, or
the base image, and check the affected version and execution path. Fix applicable,
actionable findings, using the smallest compatible dependency update where
needed, then rerun security checks and the complete Rails suite. Unfixed image
vulnerabilities and lower severities remain visible for review even when they do
not block CI. Report unresolved base-image vulnerabilities rather than changing
platforms or hiding them merely to obtain a clean report.

Do not add an ignore entry solely to make CI pass. A persistent suppression must
identify the exact warning fingerprint or advisory, explain with evidence why it
is a false positive or an explicitly accepted risk, and record the accepting
owner and review date in this document alongside the tool's narrow ignore entry.
Risk acceptance requires an explicit maintainer decision. Reassess suppressions
when code, dependencies, or deployment assumptions change. No persistent
suppressions are introduced by this integration.

### Bundled Ruby JSON implementation

The official `ruby:4.0-slim` image checked on 2026-10-15 runs Ruby 4.0.7 but
still includes the vulnerable default JSON 2.18.0. Installing the locked JSON
3.0.2 makes normal application loads safe, but leaves the older implementation
available through explicit activation or standard-library paths. See the
[upstream advisory for CVE-2026-33210](https://github.com/ruby/json/security/advisories/GHSA-3m6g-2423-7cp3).

After Bundler installs the locked gems, the Dockerfile removes the separate
default JSON implementation: `json.rb` and the `json/` namespace in the Ruby
library and native-extension directories, plus its default gemspec, gem
directory, extension directory and cached gem where present. Ruby's `RbConfig`
and RubyGems metadata determine these paths; no Ruby patch-version directory is
hard-coded. The build first requires a patched, non-default JSON gem and refuses
overlapping storage with that installed gem. It does not delete the complete
default gemspec's file list, which can include build-only or unrelated files.
The locked gem, its native extensions, other standard libraries and their
license notices remain intact. No dependency version or scanner policy changes.

Every image build runs `ruby test/container_json.rb` and
`bundle exec ruby test/container_json.rb` in fresh processes. These checks
require the installed patched JSON implementation, absence of the default
Ruby/native namespace and unwanted JSON package artifacts, working native
parser/generator extensions, Unicode round trips, literal percent-bearing
duplicate-key errors and standard-library imports. Run the complete Rails image
tests, production startup/readiness and the unchanged Trivy gate as described
above; a successful default `require "json"` alone is insufficient evidence.

For future Ruby/base-image updates, inspect the default JSON specification and
actual library/native paths again. Prefer an official compatible base containing
a fixed implementation when available, and reassess whether this cleanup is
still needed. Repeat both plain and bundled checks, explicitly test that an old
JSON version cannot be activated in a fresh Ruby process, inspect residual files,
and scan the exact tested image. Unexpected layout or shared-storage changes must
be investigated rather than bypassing the build checks.


### Initial baseline (2026-09-29)

Brakeman 8.0.6 initially reported two findings. The EOL Ruby warning referred to
stale `Gemfile.lock` metadata for Ruby 3.2.3, while the application image already
ran Ruby 3.4.11. Updating only the locked Ruby metadata resolved that mismatch.
The mass-assignment warning concerned the CSR publication index map. The service
already selected only the request's own areas and converted each index to an
integer, so the map could not mass-assign model attributes. The controller now
explicitly permits only those area names, removing `permit!` without an ignore.
The repeat scan reported zero warnings and zero errors.

bundler-audit 0.9.3 found no advisories for the locked dependencies using
ruby-advisory-db commit `47b5bdca2771ccac35faf579c4fcea1dc8d5726a`. Existing gem
versions were preserved. The image build passed RuboCop with `rubocop-rake`, and
the PostgreSQL/Consul Rails suite passed 270 tests and 3,752 assertions with no
failures, errors, or skips. No UI or screenshot changes were needed.


Trivy 0.74.0 scanned the same image used for those tests,
`sha256:01a639c19d42eed4f4afab2de6c31047aa979dcd6e2255c7c0db7aed1b8fbdb5`,
built from the refreshed `ruby:3.4-slim` base (Debian 13.7). It reported 2,921
package/advisory occurrences, including repeated source-package advisories:

| Severity | OS packages | Ruby libraries |
| --- | ---: | ---: |
| CRITICAL | 1 | 0 |
| HIGH | 134 | 0 |
| MEDIUM | 1,461 | 0 |
| LOW | 819 | 1 |
| UNKNOWN | 505 | 0 |

None of the 2,920 OS occurrences had a fixed version in Trivy's Debian data.
The fixable HIGH/CRITICAL gate passed. These are inherited distribution/build
package findings, not newly discovered CCI-UI code vulnerabilities. They remain
visible in the complete reports and must not be described as a clean image.

Of these, 2,125 occurrences concern `linux-libc-dev`, including the sole CRITICAL
finding, [CVE-2026-43185](https://security-tracker.debian.org/tracker/CVE-2026-43185).
This installed package supplies [userspace development headers](https://packages.debian.org/trixie/linux-libc-dev),
not the running kernel or the vulnerable ksmbd server. The image scan does not
establish whether a deployment host's kernel is vulnerable. No kernel advisory
was suppressed. CVE-2026-16742 is attributed to `libsystemd0`/`libudev1`, but the
vulnerable `systemd-homed` executable is absent from this image.

The other HIGH advisories concern util-linux mount/namespace operations
(CVE-2026-76642 and CVE-2026-78408 through CVE-2026-78410), privileged libacl
pathname operations (CVE-2026-54369), Perl Archive::Tar parsing
(CVE-2026-9538), and ncurses `infocmp` parsing (CVE-2025-69720). Their packages
remain present. Application-level exploitability of the remaining distribution
findings has not been established, so they remain unresolved upstream risks,
not accepted-risk suppressions. The refreshed base and current Debian package
installation did not provide fixes. No distribution switch, broad dependency
upgrade, or build-toolchain refactoring was made solely to empty the report.

The LOW Ruby finding, CVE-2026-54696, concerns the base image's default
`json-2.9.1.gemspec`. The application lockfile already selects patched JSON 2.21.2,
and both early operational logging before Rails boot and `bundle exec ruby`
were verified to load 2.21.2. Explicitly invoking the old default gem remains a
base-image concern. No ignore entry or redundant gem update was added.

The SARIF and complete JSON reports were generated successfully, and synthetic
reports verified the image gate's blocking/nonblocking cases. `actionlint`
validated the workflow. GitHub-hosted execution, SARIF acceptance by the live
repository, and Docker Hub publication require the subsequent GitHub run and
were not exercised by this local validation.
