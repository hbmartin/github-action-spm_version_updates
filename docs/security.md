# Security guide

See the [workflow index](../examples/README.md) for trusted Danger setup and fork checks.

How the action touches the network and your tokens, what pull requests from
forks can and cannot do, and how to lock down runs on untrusted input.

## What the action actually does

- Reads dependency URLs from your `.xcodeproj` or `Package.swift` manifests in
  the checked-out workspace.
- Contacts each dependency's git host with `git ls-remote` to list version
  tags and branch heads. The GitHub token is **not** used for these lookups.
- Uses `github-token` (default: the job's automatic `${{ github.token }}`)
  only to post, update, or delete the PR comment and — with
  `open-tracking-issue: true` — the tracking issue.

URLs with embedded credentials are redacted before they appear in logs,
outputs, or the PR comment.

## Threat model: pull requests from forks

On your own branches, contacting the hosts named in your manifests is routine.
A pull request from a fork, however, can rewrite those URLs, so treat fork
runs as untrusted:

- **Fork PRs get a read-only `GITHUB_TOKEN` and no repository secrets by
  default on `pull_request`.** Run the check with `comment: false` and read
  the results in the step summary and annotations. See the
  [fork workflow](#hardened-fork-pr-workflow) for the required settings and the
  [separate publisher](#commenting-on-fork-prs) if you need comments.
- **Fork PR manifests and lockfiles are untrusted input.** A fork can change
  the dependency URLs used by `git ls-remote`. Keep credentials and private
  network access out of the fork job and validate the declared dependency hosts.

## Transport restrictions

Version lookups run git non-interactively (`GIT_TERMINAL_PROMPT=0`, so a
credential prompt fails instead of hanging) and limit it to the `https`,
`ssh`, and `git` transports via `GIT_ALLOW_PROTOCOL`. The `file` and `ext`
transports and remote helpers are blocked, so a manifest URL cannot read local
files or execute helper programs on the runner. Lookups are retried a bounded
number of times and then fail the run — an unreachable dependency is never
silently treated as "no updates".

## Restricting hosts with `allow-hosts`

`allow-hosts` validates the hostname declared in each dependency URL that
requires a lookup before passing that URL to Git. Use runner egress controls
to enforce network destinations after Git applies its own configuration or
follows redirects.

```yaml
with:
  package-manifest-paths: Modules/Package.swift
  allow-hosts: github.com,gitlab.example.com
```

Matching semantics:

- Hostnames match **exactly** and case-insensitively — `github.com` does not
  allow `evil-github.com` or `sub.github.com`.
- Schemes, credentials, paths, and ports are ignored, so
  `https://github.com/foo/bar`, `git@github.com:foo/bar.git`, and
  `ssh://git@github.com:2222/foo/bar` all match `github.com`.
- An empty `allow-hosts` (the default) allows any host reachable over the
  allowed transports.

When a lookup requires a host that is outside the list, the action fails
before invoking Git for that dependency and writes `blocked=true` plus an
`error-message` output naming the dependency and host.

## Hardened fork-PR workflow

Use the cookbook's [two-job `pull_request` workflow](cookbook.md#checking-pull-requests-from-forks).
The fork job inherits `contents: read`, disables checkout credential
persistence, and posts results to the step summary and annotations. The
same-repository job declares both `contents: read` and `pull-requests: write`
at the job level to post the PR comment.

In private repositories, verify that the settings for sending write tokens
and secrets to fork workflows are disabled. See [GitHub's private-fork settings](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository#enabling-workflows-for-forks-of-private-repositories).

List private dependencies in `ignore-repos` on the fork job so it skips them
before checking the hostname or looking up tags. On every run that checks
private dependencies, keep `cache-version-tags: false`. Tag persistence
requires explicit opt-in from v4. Then delete existing tag caches as the
[cookbook](cookbook.md#checking-pull-requests-from-forks) describes. Fork PR
workflows, including ones a fork adds, can restore caches from the default
branch and from the PR's base branch. See [GitHub's cache access rules](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching#restrictions-for-accessing-a-cache).

### Commenting on fork PRs

Keep fork checks on read-only `pull_request` and publish a small report as an
artifact. Use a separate, trusted `workflow_run` workflow with `actions: read`
and `pull-requests: write` to post the comment. Have the publisher verify the
source workflow and match the target PR to the originating run before
commenting. Validate the report and handle it as untrusted data. Keep the
publisher's code and configuration on a trusted ref and keep the fork
checkout out of that job. See the [GitHub Security Lab pattern](https://securitylab.github.com/resources/github-actions-preventing-pwn-requests/).

## Danger plugin on untrusted pull requests

Danger evaluates its `Dangerfile` as Ruby and can load code from its working
directory. A privileged Danger job must take its working directory, Gemfile,
lockfile, Dangerfile, imports, and local plugins from a trusted ref. Read
fork manifests and their `Package.resolved` files from a separate checkout
as data. Keep Git credentials and extra secrets out of the fork check.

For a Danger check that reads untrusted dependencies, use plugin version
`3.1.0` or newer within the 3.x series. In the Gemfile:

```ruby
gem "danger-spm_version_updates", "~> 3.1"
```

In the trusted Dangerfile, set the expected hostnames:

```ruby
spm_version_updates.allow_hosts = ["github.com"]
spm_version_updates.check_manifests(["../fork-source/Modules/Package.swift"])
```

`allow_hosts` uses the same declared-hostname check as `allow-hosts`. A
lookup with an off-list hostname raises before Git runs for that dependency.
If a compatible plugin is unavailable or the Danger job runs fork-provided
Ruby, use the [read-only Action workflow](#hardened-fork-pr-workflow) for fork checks.

## Checklist for untrusted runs

- [ ] Use `pull_request` with `contents: read`, `persist-credentials: false`,
      and `comment: false` for fork checks.
- [ ] Keep secrets, SSH keys, and private-network access on trusted jobs.
- [ ] Set `allow-hosts` to expected dependency hosts (`allow_hosts` in Danger).
- [ ] Ignore private dependencies on fork runs and keep private tags out of
      shared caches.
- [ ] Grant write permissions only to trusted jobs that publish results.
