# Upgrading to v4

## Choose a release

This guide describes the v4 candidate. Until the major release is published,
use a reviewed commit SHA for testing. Existing consumers can keep the
Action on `@v3` or an exact v3 tag, and keep the core and Danger gems on
`~> 3.1`. Once released, change the Action ref to `@v4` and gem constraints
to `~> 4.0`. Updating these dependencies is separate from merging this work.

## Check how manifests share pins

Omit `package-resolved-paths` when every manifest has its own adjacent
lockfile. A single invocation still shares identical remote lookups.

| Input | v3 result with latest tag 1.2.0 | v4 result |
| --- | --- | --- |
| App pins 1.0.0, then Tools pins 1.2.0 | Neither reported | App only |
| Tools then App | Both reported at 1.0.0 | App only |
| App missing its pin, Tools has one | App could borrow Tools' pin | Incomplete check for App |
| Conflicting explicit or Xcode pins | Last value wins | Skip that dependency and name both files |

For independent lockfiles, pass just the manifests.

```yaml
with:
  package-manifest-paths: |
    App/Package.swift
    Tools/Package.swift
```

If the projects intentionally share a workspace lockfile, name it once.

```yaml
with:
  package-manifest-paths: |
    App/Package.swift
    Tools/Package.swift
  package-resolved-paths: Workspace/xcshareddata/swiftpm/Package.resolved
```

Multiple explicit paths form a shared set. Ordering never pairs a manifest
with a lockfile. Identical version and revision pairs are accepted. To fix
conflicts, select one authoritative lockfile or run separate manifest groups.
For Xcode, reconcile the project-local and adjacent workspace pins. Checking
standalone lockfiles still evaluates each independently.

The Ruby checker and Danger plugin use the same rules for
`check_manifests(paths, overrides)`. Omit the second argument for independent
projects. Missing required files still fail by default. The Action's
`allow-missing-resolved: true` lets the remaining sources run. Ignoring a
repository deliberately does not count as an incomplete lookup.

## Review reports before automating edits

A skipped declaration, missing pin or conflicting resolution now produces
an incomplete report even with zero findings. GitHub keeps the report visible.
Danger also warns about unresolved pins. Parse warnings and diagnostics do
not count toward update thresholds. Policy blocks remain errors.

`updates-json` and `applied-updates-json` keep their existing shapes. Use
`resolver-operations-json` for a trusted bump job. For example, with the App
and Tools fixture the only allowed operation is

```json
[{"manifest":"App/Package.swift","lockfile":"App/Package.resolved","package_identity":"b"}]
```

An in-range update or a branch change can refresh a lockfile without a
manifest edit. Enable both `check-when-exact` and `apply-updates` for exact
pins. A successful change is required before resolving those pins. Revision
notices and above-maximum suggestions need human review. Explicit lockfile
overrides, non-manifest modes, incomplete checks, blocked checks and failed
edit batches produce no operations. On a partial failure, inspect the
successful edits in the output and the failed files in the summary. The
Action exits nonzero. Start retries from a clean checkout.

## Decide whether to cache

Tag results are reused within a run. Cross-run caching now defaults to off.
To opt in for public dependencies only, set `cache-version-tags: true`.
The default TTL is 21,600 seconds. A TTL of `0` disables persistence even
when requested. The Ruby setup bundle cache is independent.

Disabling tag persistence leaves previously saved caches intact. Review the
`spm-version-updates-tags-` entries in the repository's Actions cache list.
If earlier jobs cached private tags, disable those writers first, then remove
the old entries using the [cookbook cleanup instructions](cookbook.md#checking-pull-requests-from-forks).
Keep the fork job read-only and exclude private repositories.

## Verify the switch

Run a read-only comparison with unchanged lockfiles and the same remote
tags. Reverse the input order and compare findings by source. Expect one
lookup per shared remote and the same set of findings. Check incomplete
runs before enabling a failure threshold or the trusted bump workflow.
To roll back, restore the previous ref and gem locks, and keep tag caching
explicitly disabled for private checks.
