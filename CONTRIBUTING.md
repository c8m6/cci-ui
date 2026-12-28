# Contributing to CCI-UI

Contributions and pull requests are welcome. Develop changes on a branch, keep
each commit focused, and use the Conventional Commit format described in
[AGENTS.md](AGENTS.md). Start with the [local setup](README.md#quick-start) and
complete the validation below before opening a pull request. Report undisclosed
vulnerabilities through the private channel in [SECURITY.md](SECURITY.md).

## Licensing

By submitting a contribution, you confirm that you have the right to submit it
and intend it to be distributed as part of CCI-UI under `AGPL-3.0-or-later`. Do not
knowingly submit code, documentation, assets, or other material whose license is
incompatible with the project.

Preserve all applicable third-party copyright, attribution, and license notices.
Describe the origin and license of any new dependency or third-party material in
the pull request. If compatibility or provenance is uncertain, raise it for
review instead of making an assumption.

CCI-UI does not require a Contributor License Agreement or assignment of
copyright. Contributors retain ownership of their contributions.

## Development and validation

Push and pull-request CI runs the Rails suite directly on Ruby 3.4 with isolated
PostgreSQL and Consul services, then RuboCop, Brakeman and bundler-audit. It does
not build an application image. Before committing application changes, run the
same checks locally. Every application image build also runs RuboCop with the
`rubocop-rake` plugin before asset compilation. The rules in `.rubocop.yml`
cover application code, shared libraries, Puppet copies, scripts and tests.
Lint failures stop the build.

The separate CodeQL workflow analyzes Ruby after a push to `main`, or when
started manually. Pull requests do not run CodeQL.

```console
bundle exec rubocop --force-exclusion
# Refresh the shipped Puppet libraries after changing shared Ruby code.
ruby bin/package-puppet

CCI_CONFIG_FILE=test/config.yml RAILS_ENV=test ruby bin/rails db:prepare test
bundle exec brakeman --no-pager --confidence-level 2
bundle exec bundler-audit check --update
```

For image, runtime or deployment changes, run full validation locally or use
the manual [Build, test and publish containers workflow](.github/workflows/docker-publish.yml).
The release workflow always performs this full validation before publishing:

```console
docker build -t cci-ui:ci .
docker compose -f compose.ci.yml up --wait db consul
docker compose -f compose.ci.yml run --rm app ruby test/container_privileges.rb
docker compose -f compose.ci.yml run --rm app ruby bin/rails db:prepare test
docker compose -f compose.ci.yml down --volumes
```

Run the [image security checks](docs/container-publishing.md#run-security-checks-locally)
against the same image. Tests use isolated PostgreSQL and Consul data and
synthetic certificates. Never use production certificates, keys or secrets as
test fixtures. Local certificate files, runtime data and secrets are excluded
from version control and application images.

Update affected documentation with each change. For visible UI changes, review
and refresh affected screenshots using the isolated
[screenshot stack](script/screenshots/compose.yml) and
[capture script](script/screenshots/capture.cjs). Screenshots must show the actual
application with synthetic data. Remove the disposable stack afterwards with
`docker compose -f script/screenshots/compose.yml down --volumes`.

In a persistent development environment, finish by rebuilding and starting the
local stack, check `http://localhost:3000`, and leave it running for manual testing:

```console
docker compose -f compose.yml up --build -d --wait
```

See [AGENTS.md](AGENTS.md) for the complete validation and commit conventions,
including cleanup in ephemeral environments. Report any validation that could
not be run and its blocking dependency.

## Community and security

Follow the [code of conduct](CODE_OF_CONDUCT.md) in project interactions.
Report undisclosed vulnerabilities using [SECURITY.md](SECURITY.md), rather than
posting details in public issues or pull requests.
