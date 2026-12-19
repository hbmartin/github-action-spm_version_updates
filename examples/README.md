# Choosing a Swift dependency workflow

Copy the selected YAML to `.github/workflows/` and replace the sample paths.
Choose one row for each source and trigger. A separate Action invocation
writes its own summary. Only one invocation should own a sticky PR comment
or a tracking issue. Set `comment: false` on additional checks.

| Trigger | Owner | Access |
| --- | --- | --- |
| Internal PRs only | [Manifest check](basic.yml) or [Xcode check](xcode.yml) | One PR comment |
| Internal and fork PRs | [Two mutually exclusive jobs](pull-request.yml) | Fork job reads public dependencies only |
| Internal PRs with Danger | [Trusted job](danger.yml) and [Dangerfile](Dangerfile) | Keep only the fork job from [pull-request.yml](pull-request.yml) alongside Danger |
| Schedule or manual run | [Tracking issue](tracking.yml) | One issues writer on the default branch |
| Scheduled or manual updates | [Released v3 recipe](bump-v3.yml) | One bot branch. Use instead of tracking the same manifests on the same schedule |
| Preview of automatic updates | [Resolver operations](bump.yml) | Requires the proposed v3.2.0 or later with `resolver-operations-json`. Wait for that output before using this workflow |

Use a committed adjacent `Package.resolved` with each manifest in a bump job.
The preview checks every operation before running Swift and only opens a PR
when the expected lockfiles changed. The example authorizes `Modules`. Adapt
the checkout paths, resolver allowlist and PR paths together.

Replace the fork job's `ignore-repos` sample with every private remote, or
limit the job to manifests containing public dependencies only. Restrict hosts,
omit secrets, leave checkout credentials disabled and disable persistent tag
caching for private dependencies. Keep trusted Ruby, Gemfile, Gemfile.lock
and Dangerfile on the base branch. Add the plugin to that Gemfile before
enabling [danger.yml](danger.yml). The trusted checkout fetches full history so
Danger has both commits locally after checkout removes its credentials.

On a single runner, run Xcode first if needed. Its bundle also covers
manifest and lockfile checks. Subsequent checks can use `setup-ruby: false`
while the installed Ruby stays on PATH. A manifest-only setup omits
`xcodeproj`, so enable setup again before an Xcode check.

After editing a workflow here run `bundle exec rake docs:examples` and
`actionlint examples/*.yml`.
