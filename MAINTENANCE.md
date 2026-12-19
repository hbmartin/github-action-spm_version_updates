# Maintenance Guide

This document provides instructions for maintaining, developing, and releasing the Swift Package Version Updates GitHub Action.

See the [refactor implementation plan](docs/refactor-plan.md) for proposed
changes to the checker, workflow examples and release process. Each planned
work item lists its dependencies and acceptance criteria.

## Development Setup

### Prerequisites

- Ruby 3.3 or newer
- Bundler 4.1.1
- Git

### Local Development

1. **Clone the repository**:

   ```bash
   git clone https://github.com/hbmartin/github-action-spm_version_updates.git
   cd github-action-spm_version_updates
   ```

2. **Install dependencies**:

   ```bash
   bundle install
   ```

3. **Run tests**:

   ```bash
   bundle exec rspec
   ```

4. **Test locally with fixture**:

   ```bash
   GITHUB_WORKSPACE="$(pwd)" \
     INPUT_XCODE_PROJECT_PATH=spec/support/fixtures/UpToNextMajor.xcodeproj \
     bundle exec ruby action/lib/action.rb
   ```

## Code Structure

The repository hosts three layered components: the core checker gem, the
Danger plugin gem that wraps it, and the composite GitHub Action that drives
it directly. Both gems are released from this repository in lockstep.

### Core gem (`gems/spm_version_updates/`)

- **`lib/spm_version_updates/spm_checker.rb`** - Core SPM version checking logic
- **`lib/spm_version_updates/git_operations.rb`** - Git operations for version discovery
- **`lib/spm_version_updates/xcode_parser.rb`** - Xcode project and Package.resolved parsing
- **`lib/spm_version_updates/version.rb`** - The single version constant for both gems

### Danger plugin gem (`gems/danger-spm_version_updates/`)

- **`lib/spm_version_updates/plugin.rb`** - The `Danger::DangerSpmVersionUpdates` plugin
- **`lib/danger_plugin.rb`** - Danger's plugin discovery entry point

### GitHub Action (`action/` + `action.yml`)

- **`action.yml`** - GitHub Action metadata and configuration (must stay at the repo root)
- **`action/lib/action.rb`** - Main entry point and argument parsing
- **`action/lib/github_integration.rb`** - GitHub API integration and PR comments
- **`action/Gemfile`** - Action runtime bundle; depends on the core gem by path

### Test Files

- **`spec/core/`** - Core checker specs (must pass with only the core gem's isolation bundle)
- **`spec/action/`** - Action, reporter, and GitHub integration specs
- **`spec/plugin/spm_version_updates_spec.rb`** - Danger plugin test suite
- **`spec/support/fixtures/`** - Test Xcode projects and Package.resolved files

## Making Changes

### Code Changes

1. **Create a feature branch**:

   ```bash
   git checkout -b feature/your-feature-name
   ```

2. **Make your changes** to the Ruby files in `gems/*/lib/` or `action/lib/`

3. **Update tests** in `spec/` if needed

4. **Test your changes**:

   ```bash
   bundle exec rspec
   GITHUB_WORKSPACE="$(pwd)" INPUT_XCODE_PROJECT_PATH=spec/support/fixtures/UpToNextMajor.xcodeproj bundle exec ruby action/lib/action.rb
   ```

5. **Update documentation** if adding new features or changing behavior

### Adding New Features

1. **Update `action.yml`** if adding new input parameters
2. **Update `action/lib/action.rb`** to handle new arguments
3. **Add appropriate logic** to core modules
4. **Add tests** for new functionality
5. **Regenerate the README tables** — the input/output tables in README.md are
   generated from `action.yml`: edit the descriptions there and run
   `bundle exec rake docs:tables` (CI fails on drift via `docs:tables:check`)

### Runtime Dependency Changes

1. **Update the right Gemfile/gemspec**: `gems/*/​*.gemspec` for gem runtime
   dependencies, `action/Gemfile` for action runtime dependencies (mirror any
   action runtime change in the root `Gemfile`, which is the dev bundle)
2. **Run `bundle install`** at the root and `bundle lock` in `action/` to refresh both committed lockfiles
3. **Verify the manifest fast path** with `BUNDLE_WITHOUT=development:test:xcode`
4. **Verify the composite action** in a real GitHub Actions workflow so `ruby/setup-ruby` caching is exercised
5. **Verify `setup-ruby: false`** only after an earlier invocation has installed the same or a superset of runtime dependencies

### Known Latest-Version Blockers

Both bundles use the newest releases allowed by the parent gems and the
Ruby 3.3 minimum. Use `bundle outdated --strict` at the root and in `action/`
to check for compatible dependency updates.
Do not add explicit pins for these transitive gems unless a security advisory
requires it; let Bundler pick up future compatible parent releases naturally.

| Gems | Current blocker | Recheck criteria |
| --- | --- | --- |
| `CFPropertyList`, `atomos`, `colored2` | `xcodeproj 1.28.1` requires `CFPropertyList < 4.0`, `atomos ~> 0.1.3`, and `colored2 ~> 3.1`. The root bundle also pulls `colored2 ~> 3.1` through `cork`. | Recheck when the parent gems relax those constraints and run the Xcode parser specs before accepting the lockfile update. |
| `diff-lcs` | `rspec-expectations` and `rspec-mocks` require `diff-lcs < 2.0`. | Recheck after RSpec releases support for `diff-lcs 2.x`, and review matcher diff output for behavior changes. |
| `lumberjack` | `guard 2.21.0` requires `lumberjack < 2.0`. | Recheck when Guard supports `lumberjack 2.x`. |

Version 3 of both gems raises the minimum from Ruby 3.2 to 3.3.
Callers using `setup-ruby: false` also need Ruby 3.3 or newer for the action bundle.

## Testing

### Unit Tests

```bash
# Run all tests
bundle exec rspec

# Run specific test file
bundle exec rspec spec/plugin/spm_version_updates_spec.rb

# Prove the core gem stays free of danger/octokit dependencies
BUNDLE_GEMFILE=gems/spm_version_updates/Gemfile bundle install
BUNDLE_GEMFILE=gems/spm_version_updates/Gemfile bundle exec rspec spec/core

# Run with coverage
bundle exec rspec --format documentation
```

### Integration Testing

```bash
# Test with real Xcode project
GITHUB_WORKSPACE=/path/to/real/project \
  INPUT_XCODE_PROJECT_PATH=MyApp.xcodeproj \
  bundle exec ruby action/lib/action.rb
```

### GitHub Actions Testing

Create a test repository or use a branch to test the action in a real GitHub Actions environment:

```yaml
name: Test Action
on:
  push:
    branches: [ test-* ]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: ./  # Use local action
        with:
          xcode-project-path: 'spec/support/fixtures/UpToNextMajor.xcodeproj'
```

## Release Process

### Version Strategy

This action follows semantic versioning:

- **Major (v3.0.0)** — Breaking changes to the action or gems
- **Minor (v3.1.0)** — Backward-compatible features
- **Patch (v3.0.1)** — Backward-compatible fixes

This code line requires release version `4.0.0` or later. Cut v3 maintenance
releases from the last compatible v3 checkout using its own release guard.
The gem version changes separately in a release PR. See the [v4 migration guide](docs/upgrading-to-v4.md).

### Prepare and review

Use Python 3.9+, Git, the GitHub CLI and the development bundle. Replace
`X.Y.Z` and `PR_NUMBER` below. Keep both trusted publishers registered for
this repository and `push_gem.yml` on RubyGems. Follow the procedure from the
matching maintenance line when fixing an older major.

Before merging the v4 cutover, create `maintenance/v3` from the last green
v3-compatible commit containing these release workflows. Protect that branch
and use it as the base for all subsequent v3 fixes. After the cutover, use
`maintenance/v3` for v3 and `main` for current releases. Run the commands
below from a checkout of the corresponding line.

1. Start a clean release branch from the selected base. Review the changelog,
   migration notes, consumer references and any version-specific examples.
   Commit those changes before preparation.
2. Run `bundle exec rake 'release:prepare[X.Y.Z]'`. This builds the gems
   and installs the frozen Action bundle in a temporary clone. It commits
   the version and tracked locks locally. A failed refresh leaves the source
   checkout intact. Fix the failure and rerun.
3. Push just the branch with `git push --no-follow-tags -u origin HEAD` and
   open a release PR against that same base. Inspect lockfile changes and run CI.
   Review fixes belong on that branch. Merge commits and squash merges both
   work.

### Tag and publish

1. After merging, wait for the CI and E2E **push** runs on the merged SHA.
   From the same repository with `origin` pointing at the upstream repo run
   `bundle exec rake 'release:tag[X.Y.Z,PR_NUMBER]'`. It checks the PR,
   ancestry, version, locks, checks and remote tags. A successful push of
   `vX.Y.Z` starts `push_gem.yml`. A repeat at the same SHA does nothing.
   Stop on conflicting tags. Never move a published exact tag.
2. Each gem gets a fresh runner and trusted credentials. Core publishes first.
   Wait for the registry to confirm it before the plugin publishes. For a
   timeout or partial publication, use **Re-run failed jobs** on Push Gem.
   The registry check skips live versions and stops on inconsistent state.
   Investigate a plugin without its core before proceeding.
3. Once **both** versions are available, review the [Marketplace
   release](#github-marketplace), select the exact tag and publish a stable
   GitHub release. Mark the current line as latest. For v3 maintenance after
   v4 ships, clear **Set as the latest release** to keep Pages on v4.
   Only the latest release builds Pages. Both lines advance their floating tag.
   Promotion verifies the GitHub release, exact SHA, release line and registry.
   A lease protects the floating ref during concurrent runs. To recover a
   missed event, run `gh workflow run move_major_tag.yml --ref main -f tag=vX.Y.Z`.
   This loads the promotion tool from the default branch and verifies the
   separate tagged checkout, including historical v3 releases and the original
   v2.0.0 commit. Stale versions cannot replace newer ones.
4. Verify `git ls-remote --refs origin refs/tags/vX refs/tags/vX.Y.Z` shows
   the same SHA. Check the Marketplace listing, open Pages and run
   `gh workflow run e2e.yml --ref vX` for the released Action.

Run `python3 spec/support/release_fixture.py` for an offline rehearsal. It
uses temporary local remotes and simulated GitHub and RubyGems responses.

### Documentation corrections

Pages hosts one latest stable site. For a correction, branch from the latest
published exact tag and review a documentation-only change to that branch.
Run `bundle exec rake docs docs:check docs:tables:check docs:examples:check`.
Dispatch `docs.yml` on the reviewed branch. Release code and lockfiles must
match the latest tag. Use an updated branch name when the reviewed revision
changes. For a released recipe, edit its YAML in `examples/` and regenerate
the guide with `bundle exec rake docs:examples`. Commit both changes together.
Keep preview recipes out of the correction branch. A failed build
leaves the deployment intact. Retry the failed run at the same SHA. Verify the
version on the landing page and all three documentation links.

## GitHub Marketplace

1. Open the root [`action.yml`](action.yml) on GitHub and click **Draft a release**.
   For subsequent releases, open **Draft a new release** from the Releases page.
2. In **Release Action**, select **Publish this Action to the GitHub Marketplace**.
   If the checkbox is disabled pending the Marketplace Developer Agreement,
   the repository owner must accept the agreement.
3. Verify that the action metadata passes validation and select
   **Dependency management** as the primary category.
4. Select the existing stable tag, add the release title and notes, and click
   **Publish release**. GitHub requires two-factor authentication for publishing.

See [GitHub's Marketplace publishing guide](https://docs.github.com/en/actions/how-tos/create-and-publish-actions/publish-in-github-marketplace)
for the complete procedure.

## Troubleshooting

### Common Development Issues

1. **Tests fail**:
   - Check fixture files haven't been corrupted
   - Verify Ruby version compatibility
   - Check for dependency version conflicts

2. **Action doesn't work in GitHub**:
   - Verify action.yml syntax
   - Check that `ruby/setup-ruby` installed dependencies from this action directory
   - If `setup-ruby: false` is set, confirm an earlier action invocation in the same job ran with `setup-ruby: true`
   - Ensure all required files are included in repository

### Debug Mode

Enable debug output by setting environment variables:

```bash
DEBUG=true GITHUB_WORKSPACE="$(pwd)" INPUT_XCODE_PROJECT_PATH=MyApp.xcodeproj bundle exec ruby action/lib/action.rb
```

## Security Considerations

### Dependencies

- **Regularly update Ruby gems**: `bundle update`
- **Monitor security advisories**: Use `bundle audit`
- **Keep Ruby runtime updated**: Update `ruby-version` in `action.yml` and CI when needed

### GitHub Token Handling

- **Never log tokens**: Ensure no debug output includes GITHUB_TOKEN
- **Use minimal permissions**: Only request necessary GitHub API permissions
- **Handle token absence gracefully**: Action should work without token (no comments)

### User Input Validation

- **Validate file paths**: Prevent directory traversal attacks
- **Sanitize repository URLs**: Ensure they're valid git URLs
- **Limit input sizes**: Prevent resource exhaustion

## Monitoring and Analytics

### Usage Metrics

Monitor action usage through:

- GitHub repository insights
- Marketplace analytics
- GitHub API usage (if applicable)

### Error Tracking

- Monitor GitHub Actions logs for common failures
- Track issues opened against the repository
- Watch for patterns in support requests

## Support and Community

### Issue Management

1. **Label issues appropriately**: bug, enhancement, question, etc.
2. **Provide issue templates** for bug reports and feature requests
3. **Respond promptly** to user questions
4. **Create reproducible test cases** for reported bugs

### Documentation Maintenance

- **Keep README.md current** with latest features
- **Update examples** to reflect best practices
- **Keep GitHub Release notes accurate** for all user-facing changes
- **Provide migration guides** for breaking changes

This maintenance guide should be updated as the project evolves and new processes are established.
