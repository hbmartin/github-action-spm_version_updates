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

This code line requires release version `3.0.0` or later. Cut any v2 maintenance
release from a branch that preserves v2 compatibility.

### Pre-Release Checklist

Replace `X.Y.Z` with the intended release version. Keep these variables in
the same shell for the release commands below.

```bash
release_version=X.Y.Z
release_tag="v${release_version}"
release_branch="release/${release_tag}"
major_tag="v${release_version%%.*}"
```

1. **Update documentation and commit it first**:
   - Update any version strings in documentation
   - Update README examples to use the new version

   Commit these before bumping so the working tree is clean and the release
   tag includes the documentation changes.

2. **Bump the version with the rake task** (do not edit version files by hand):

   ```bash
   bundle exec rake "bump[$release_version]"
   ```

   This single command keeps everything that must stay in lockstep in sync:
   - rewrites `SpmVersionUpdates::VERSION` in
     `gems/spm_version_updates/lib/spm_version_updates/version.rb` (both gems
     release from this single constant; the pushed tag must match it)
   - regenerates every `Gemfile.lock` that embeds the path-gem version,
     including `action/Gemfile.lock` (the frozen install on runners records the
     path gem's version, so a stale action lockfile breaks every action run)
   - commits the bump and creates `$release_tag` locally

   It refuses to run on a dirty working tree, with a malformed version, or
   with a version that is not greater than the current one. It does **not**
   push anything — pushing the tag is the explicit release trigger (see below).

3. **Test thoroughly**:
   - Run full test suite: `bundle exec rspec`
   - Test the composite action in GitHub Actions
   - Test with real Xcode projects
   - Test in actual GitHub Actions environment

### Creating a Release

1. **Prepare the release branch**:

   ```bash
   # Ensure you're on main branch
   git checkout main
   git pull origin main
   
   # Create release branch
   git checkout -b "$release_branch"
   ```

2. **Run the pre-release checklist above**. Commit any documentation updates,
   then run the bump task to create the bump commit and `$release_tag` locally.

3. **Push the branch and create a Pull Request** for review — push the branch
   only, not the tag:

   ```bash
   git push --no-follow-tags origin "refs/heads/$release_branch"
   ```

   If review feedback requires more commits on the release branch, run this
   from the final release commit. The lookup must succeed and confirm that
   the exact tag is absent from `origin` before the local tag can move.

   ```bash
   remote_tag=$(git ls-remote --refs origin "refs/tags/$release_tag") &&
     test -z "$remote_tag" &&
     git tag -f "$release_tag" HEAD
   ```

   Stop if this command fails. A published release tag must keep pointing at
   its original commit.

4. **After PR approval and merge**, push the tag the bump task created:

   ```bash
   git push --no-follow-tags origin "refs/tags/$release_tag"
   ```

   Merge the release PR with a merge commit (not a squash) — the tag points at
   the final release commit, which must remain reachable from `main`.

   Pushing the tag triggers `push_gem.yml`, which verifies the tag against the
   version constant, then publishes `spm_version_updates` followed by
   `danger-spm_version_updates` to RubyGems via trusted publishing. Both gems
   need a trusted publisher registered on rubygems.org for this repository and
   workflow (a *pending* publisher must be registered before the first release
   of a new gem).

5. **Publish the GitHub release** after both gem versions appear on RubyGems.
   Use the [Marketplace release form](#github-marketplace) and select the
   existing release tag. Set it as the latest release and include upgrade notes
   for any breaking changes.

   Publishing the release triggers `move_major_tag.yml`, which first verifies
   that both gems are live on RubyGems at the release version and then moves
   the floating major tag to the released commit. If gem publishing fails,
   the workflow fails and the floating tag does not move —
   fix the gem release, then retry via the workflow's `workflow_dispatch`
   with the release tag (editing a published release does not re-fire the
   event). Prereleases and non-`vX.Y.Z` tags do not move the floating tag.

### Post-Release Tasks

1. **Verify the floating major tag moved** (automated by `move_major_tag.yml`):

   ```bash
   # Both refs should point to the same commit.
   git ls-remote --refs origin "refs/tags/$major_tag" "refs/tags/$release_tag"
   ```

2. **Verify marketplace listing**:
   - Check the version and metadata on the [Marketplace listing](https://github.com/marketplace/actions/swift-package-version-updates).
   - Check the GitHub Pages deployment from the release tag and open the published upgrade guide.

3. **Test the released version** with the GitHub CLI. The E2E workflow checks
   out the floating major tag and runs the action from that checkout.

   ```bash
   gh workflow run e2e.yml --ref "$major_tag"
   ```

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
