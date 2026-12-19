# Cookbook

Complete workflows for common setups. The [README](../README.md) covers the
basic pull-request check; these recipes assemble the other pieces — scheduled
runs, fork-safe triggers, merge gating, and consuming `updates-json`.

Choose the owner for each event in the [workflow index](../examples/README.md).

## Weekly report as a tracking issue

On runs without a pull request context, `open-tracking-issue: true` keeps a
single issue updated with the report and closes it automatically once
everything is up to date — no PR required.

<!-- example:tracking -->
```yaml
name: Weekly SPM dependency report
on:
  schedule:
    - cron: '0 6 * * 1'
  workflow_dispatch:

permissions:
  contents: read
  issues: write

jobs:
  spm-updates:
    if: github.ref == format('refs/heads/{0}', github.event.repository.default_branch)
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          persist-credentials: false
      - uses: hbmartin/github-action-spm_version_updates@v3
        with:
          package-manifest-paths: Modules/Package.swift
          cache-version-tags: false
          comment: false
          open-tracking-issue: true
```
<!-- /example:tracking -->

The issue number and URL are available as the `tracking-issue-number` and
`tracking-issue-url` outputs.

If this job looks up private dependencies, set `cache-version-tags: false`.
See the [fork cache guidance](#checking-pull-requests-from-forks).

## Checking pull requests from forks

Use `pull_request` for fork checks. This workflow gives the fork job a
read-only token and sends its results to the step summary and annotations.
The same-repository job has its own permissions for posting PR comments.
Use only the fork job when Danger covers same-repository PRs and the Action
covers fork PRs.
For private repositories, keep the options that send write tokens and
secrets to fork workflows disabled.

<!-- example:pull-request -->
```yaml
name: SPM pull requests
on:
  pull_request:

permissions:
  contents: read

jobs:
  spm-version-updates:
    if: github.event.pull_request.head.repo.full_name == github.repository
    runs-on: ubuntu-latest
    permissions:
      contents: read
      pull-requests: write
    steps:
      - uses: actions/checkout@v4
        with:
          persist-credentials: false
      - uses: hbmartin/github-action-spm_version_updates@v3
        with:
          package-manifest-paths: Modules/Package.swift
          cache-version-tags: false

  spm-version-updates-fork:
    if: github.event.pull_request.head.repo.full_name != github.repository
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          persist-credentials: false
      - uses: hbmartin/github-action-spm_version_updates@v3
        with:
          package-manifest-paths: Modules/Package.swift
          cache-version-tags: false
          ignore-repos: https://github.com/your-org/private-package
          allow-hosts: github.com
          comment: false
```
<!-- /example:pull-request -->

Set `allow-hosts` to the expected dependency hosts and list private
dependencies in `ignore-repos` on the fork job.

Fork PR workflows can restore caches saved on the default branch and on the
PR's base branch, and a fork can target any branch. This holds even without
a fork job, because a fork PR can add its own workflow. Set
`cache-version-tags: false` on every invocation that looks up private
dependencies, unless its job runs on `pull_request`. Caches saved by
`pull_request` runs belong to that PR's merge ref, which other PRs can't
restore.

Each run restores the newest tag cache and saves all of it again, so private
tags spread into caches from jobs that check only public dependencies. After
the workflow change merges, delete every tag cache:

```sh
gh cache list --key spm-version-updates-tags- --limit 1000 --json id --jq '.[].id' |
  xargs -n1 gh cache delete
```

See the [security guide](security.md#hardened-fork-pr-workflow).

### Commenting on fork PRs

If fork PRs need a comment, keep the check read-only and use a separate,
trusted workflow to publish the report. See the [trusted publisher pattern](security.md#commenting-on-fork-prs).

## Blocking merges on major updates

`fail-on: major` fails the job when a major semantic-version update exists —
after the outputs, step summary, annotations, and PR comment have all been
written, so the failure is explained where reviewers look. Make the check
required in branch protection to actually block the merge.

```yaml
- uses: hbmartin/github-action-spm_version_updates@v3
  with:
    xcode-project-path: MyApp.xcodeproj
    fail-on: major   # 'minor' also fails on minor; 'patch' fails on any semantic update
```

## Posting updates to Slack

`updates-json` is a machine-readable mirror of the report. Pipe it through
`jq` into anything — here, a Slack incoming webhook:

```yaml
- id: spm
  uses: hbmartin/github-action-spm_version_updates@v3
  with:
    package-manifest-paths: Modules/Package.swift

- name: Notify Slack
  if: steps.spm.outputs.updates-found != '0'
  env:
    UPDATES_JSON: ${{ steps.spm.outputs.updates-json }}
    SLACK_WEBHOOK_URL: ${{ secrets.SLACK_WEBHOOK_URL }}
  run: |
    payload="$(jq -n --argjson updates "$UPDATES_JSON" \
      '{text: ("📦 SPM updates available:\n" + ([$updates[]
          | "• " + (if .package and .current_version and .available_version
                    then "\(.package): \(.current_version) → \(.available_version)"
                    else .message end)
        ] | join("\n")))}')"
    curl -sS -X POST -H 'Content-type: application/json' --data "$payload" "$SLACK_WEBHOOK_URL"
```

Every update object has a `message`; the structured fields are present "when
available", so the recipe falls back to `message` for anything unusual.

## Opening an automatic bump PR

Use your project's Swift toolchain. Scheduled runs use the default branch,
and manual runs check the full branch ref. An explicit checkout ref lets
each retry fetch the branch tip.

The resolver step uses `source` and `package_identity` to refresh the
lockfiles for in-constraint version updates, branch updates, and any exact
pins successfully rewritten by apply mode. A failed check or resolver step
stops the job before PR creation.

The resolver refreshes the `Package.resolved` next to each manifest. Don't use
this recipe when `package-resolved-paths` points the check at lockfiles
elsewhere, such as an Xcode workspace's. The resolver would create or change
an unused `Package.resolved` next to the manifest, and the PR would commit it
on every run. The checked lockfiles would keep reporting the same updates.

For private dependencies, follow the
[fork cache guidance](#checking-pull-requests-from-forks).

<!-- example:bump-v3 -->
```yaml
name: SPM auto-bump
on:
  schedule:
    - cron: '0 6 * * 1'
  workflow_dispatch:

permissions:
  contents: write
  pull-requests: write

jobs:
  bump:
    if: >-
      github.event_name == 'schedule' ||
      (github.event_name == 'workflow_dispatch' &&
      github.ref == format('refs/heads/{0}', github.event.repository.default_branch))
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4
        with:
          persist-credentials: false
          ref: ${{ github.ref }}

      - id: spm
        uses: hbmartin/github-action-spm_version_updates@v3
        with:
          package-manifest-paths: Modules/Package.swift
          cache-version-tags: false
          # apply-updates: true       # also rewrite supported requirements
          # check-when-exact: true    # include exact pins, which can cross majors
          comment: false

      - name: Refresh Swift package lockfiles
        shell: bash
        env:
          UPDATES_JSON: ${{ steps.spm.outputs.updates-json }}
          APPLIED_UPDATES_JSON: ${{ steps.spm.outputs.applied-updates-json }}
        run: |
          set -euo pipefail
          jq -j --argjson applied "$APPLIED_UPDATES_JSON" '
            ([.[] | select((.type == "version" or .type == "branch") and .suggested_requirement == null)]
              + [$applied[] | select(.type == "version" and .requirement_kind == "exactVersion")])
            | map(select((.source // "") != "" and (.package_identity // "") != ""))
            | unique_by([.source, .package_identity])
            | .[] | .source, "\u0000", .package_identity, "\u0000"
          ' <<< "$UPDATES_JSON" |
            while IFS= read -r -d '' source && IFS= read -r -d '' identity; do
              swift package --package-path="$(dirname -- "$source")" update -- "$identity"
            done

      - uses: peter-evans/create-pull-request@v7
        with:
          branch: spm-version-bumps
          title: Bump Swift package dependencies
          commit-message: Bump Swift package dependencies
          # token: ${{ secrets.SPM_BUMP_TOKEN }}  # start PR CI without manual approval
```
<!-- /example:bump-v3 -->

- With the default `GITHUB_TOKEN`, enable *Settings → Actions → General →
  Allow GitHub Actions to create and approve pull requests*. Matching
  `pull_request` workflows for `opened`, `synchronize`, and `reopened` wait
  for a repository writer to select **Approve workflows to run**. Push
  workflows remain suppressed for pushes made with the default token.
- To start PR workflows automatically, pass a GitHub App installation token
  or a fine-grained personal access token with read and write access to
  contents and pull requests as `token:`. In this configuration, reduce the
  workflow's default token permissions to `contents: read`.
  See [GitHub's token rules](https://docs.github.com/en/actions/concepts/security/github_token#when-github_token-triggers-workflow-runs).

Enable `apply-updates` to rewrite supported in-constraint requirements. With
`check-when-exact` also enabled, the Action can rewrite exact pins across
major versions. Updates above a declared constraint still need a manual
requirement edit. Swift resolves branch updates without a manifest edit.
Changing a pinned revision requires editing the manifest.

## Different settings per manifest in one job

Invoking the action twice lets each manifest group use its own options. Leave
`setup-ruby` enabled on the first invocation and disable it on later ones —
the runtime is already installed. Both invocations would otherwise manage the
same single PR comment, so disable commenting on all but one:

```yaml
- uses: hbmartin/github-action-spm_version_updates@v3
  with:
    package-manifest-paths: Modules/Package.swift

- uses: hbmartin/github-action-spm_version_updates@v3
  with:
    package-manifest-paths: BuildTools/Package.swift
    report-above-maximum: true
    comment: false        # the first invocation owns the PR comment
    setup-ruby: false     # runtime already installed by the first invocation
```

Manifest and resolved-only invocations can reuse the same runtime. If a job
also checks an Xcode project, run the `xcode-project-path` invocation first
or leave `setup-ruby` enabled for the first Xcode invocation so it installs
the parser gems.

If both groups should share one comment and one set of options, pass both
paths to a single invocation instead — that's the default multi-manifest
setup from the README.
