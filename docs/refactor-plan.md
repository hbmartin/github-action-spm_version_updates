# Shared analysis and update planning

**Status** — Implemented for review in six stacked PRs. The acceptance
checklists below remain the original review criteria. The baseline is v3.1.0 plus the
[workflow guidance in PR #78](https://github.com/hbmartin/github-action-spm_version_updates/pull/78).
The 22 work items below are grouped into six stacked PRs. Routine releases
remain separate. Review and merge from the bottom of the stack upward.

| Stack position | Scope | Work items |
| --- | --- | --- |
| [1 · #79](https://github.com/hbmartin/github-action-spm_version_updates/pull/79) | Compatibility fixtures, source locations and pin ownership | E1–E4 |
| [2 · #80](https://github.com/hbmartin/github-action-spm_version_updates/pull/80) | Snapshots, evaluation and the shared checker | E5–E8 |
| [3 · #81](https://github.com/hbmartin/github-action-spm_version_updates/pull/81) | Reporting, edit planning and resolver operations | A1–A2, P1–P3 |
| [4 · #82](https://github.com/hbmartin/github-action-spm_version_updates/pull/82) | Tested consumer examples | W1–W3 |
| [5 · #83](https://github.com/hbmartin/github-action-spm_version_updates/pull/83) | Release preparation, retries and documentation | R1–R4 |
| [6 · #84](https://github.com/hbmartin/github-action-spm_version_updates/pull/84) | Breaking defaults and migration | V1–V2 |

The [v4 migration guide](upgrading-to-v4.md) records the behavior changes.
The new bump recipe targets the v4 release. The cookbook retains its
v3 fallback. Hold the last PR for the v4 line. No release or tag movement
is part of this stack. Publication and Marketplace checks remain release work.

**Decision** — Keep the Ruby core gem, the Danger plugin and the root composite
Action. The core should determine what was checked, what changed upstream and
what work is possible. The integrations should choose how to present results,
which operations to perform and when to fail. Keep ordinary checks usable on
Linux without Swift or Xcode.

The first milestone was a check of two manifests that use
different versions of the same repository. It must produce one correct finding
in either input order and perform one tag lookup. The workflow and release
tracks can make progress independently of the engine.

## Why these boundaries

| Pressure at the v3 baseline | Design response |
| --- | --- |
| [SpmChecker](../gems/spm_version_updates/lib/spm_version_updates/spm_checker.rb) merges pins by URL before evaluating manifests. | Preserve the source of each pin. Share remote data across independent comparisons. |
| [ManifestParser](../gems/spm_version_updates/lib/spm_version_updates/manifest_parser.rb) strips comments for analysis while [ManifestUpdater](../gems/spm_version_updates/lib/spm_version_updates/manifest_updater.rb) scans the original text again. | Use one representation of active declarations and their editable literals. |
| [ActionReporter](../action/lib/action_reporter.rb) computes severity and supplies counts to the failure policy. Missing files travel separately from the checker result. | Produce a complete result before rendering. Decide completeness separately from update counts. |
| The [bump recipe](cookbook.md#opening-an-automatic-bump-pr) reconstructs eligibility from two JSON arrays. | Compute resolver operations in Ruby. Test the actual consumer workflow. |
| [Release preparation](../MAINTENANCE.md#release-process) tags a local commit before review. Multiple workflows coordinate RubyGems and GitHub releases. | Prepare a reviewable change, identify the merged commit once, then resume publication from verified state. |

## Delivery map

| Milestone | PRs in usual merge order | Evidence needed to move on |
| --- | --- | --- |
| [Compare two manifests correctly](#engine) | E1 → (E2 and E3) → E4 → E5 → E6 | The new path passes the two-manifest example with recorded remote data. Production still uses v3. |
| [Replace the checker internals](#checker-cutover) | E7 → E8 | All three source modes match the reviewed v3 cases. One production engine remains. |
| [Share results across integrations](#integration-adapters) | A1 → A2 | Action, Danger and direct Ruby agree on the findings for shared cases. |
| [Plan and apply changes](#workspace-changes) | P1 → P2 → P3 | Every edit and resolver operation traces back to a declaration and a pin. |
| [Replace copied integration logic](#workflows-and-documentation) | W1 → W2 → W3 | The workflows users copy are the workflows exercised by CI. W1 can start immediately. W3 needs the P3 release. |
| [Simplify publishing](#release-operations) | R1 independently, R2 → R3 → R4 | A rehearsal covers a partial publication and a retry without moving a live tag. R1 and R2 can start immediately. |
| [Introduce breaking defaults together](#major-version-cutover) | V1 → V2 | Migration examples and release checks pass against a v4 candidate. |

Each **Depends on** line identifies prerequisites within and across PRs. For example,
E2 and E3 can proceed independently after E1. Keep changes to one decision in
the same PR as its tests and documentation. Avoid unrelated dependency upgrades,
formatting sweeps or version bumps in this series. The [verification and
recovery steps](#verification-and-recovery) apply throughout.

## Target contracts

These names describe responsibilities. Prefer small immutable Ruby values
inside the core and retain existing public hashes at compatibility boundaries.
Add a type when a PR first uses it.

| Value | Information it owns |
| --- | --- |
| `CheckRequest` | Source mode and paths, normalized check options, repository rules and lookup policy for one run. |
| `DependencyDeclaration` | Source path, occurrence, original remote, normalized match key, requirement and optional literal ranges. |
| `ResolvedPin` | Lockfile path, repository, package identity when available, version and revision. |
| `Dependency` | A declaration and its resolution context, or a standalone pin in resolved-only mode. |
| `RemoteSnapshot` | Tag lists, named branch heads and lookup failures for one run. |
| `Finding` | Dependency, current value, candidate, kind, severity and reason. One dependency may have both in-range and above-maximum findings. |
| `Diagnostic` | Reason, affected source or dependency, whether analysis was incomplete and redacted detail suitable for display. |
| `CheckResult` | Findings, diagnostics, checked and skipped dependencies, completion state and derived counts. |
| `UpdatePlan` and apply result | Proposed edits, preconditions, skips and conditional resolver operations, followed by actual outcomes per file. |

Keep the source occurrence, pin ownership and Git request identity distinct.
A normalized repository key is useful for matching rules. A lookup also needs
the actual remote and request kind, including the branch name when applicable.
Neither key identifies a unique declaration.

```text
Adapters → CheckRequest → source readers → dependencies + diagnostics
                                               ↓
                               eligible lookups → RemoteSnapshot
                                               ↓
                                      pure evaluation
                                               ↓
                                          CheckResult
                                        /             \
                              reports and gates     UpdatePlan
                                                       ↓
                                                apply result
                                                       ↓
                                           resolver operations
```

Only source readers, lookup services, publishers and writers need external I/O.
The evaluator and planner should run against values alone. Rendering may add
links, messages, timing and release notes without changing findings or eligibility.

### Compatibility and rollout

- **v3** keeps the existing source modes, documented merged-pin behavior, Ruby
  entry points, callback signatures, Danger accessors, Action defaults, existing
  output schemas and exit behavior. The proposed resolver output is additive
  and needs a minor release before examples depend on it.
- **Corrections in v3** can prevent edits to inactive text and replace misleading
  success wording on incomplete checks. Record each intentional difference in
  a narrow fixture and release note. Keep counts, failure thresholds and the
  contract for partial writes stable.
- **v4 proposals** are source-scoped pin selection and opt-in persistent tag
  caching. Exercise the new pin policy through internal tests before switching
  defaults. Avoid a public migration flag or permanent duplicate engine.
- **Outside this series** are a standalone CLI, a Swift parser dependency,
  additional published gems, separate public check/report/apply Actions,
  automatic Xcode rewriting and independent gem versioning. The root Action
  stays the supported entry point. Swift remains a separate, trusted workflow
  step for refreshing lockfiles.

## Engine

### E1 — Capture the public behavior of v3

**Depends on** nothing. Add a small fixture runner under `spec/support/` and
contract examples in `spec/core/`, `spec/action/` and `spec/plugin/`. Reuse
the existing Xcode, manifest and E2E fixtures. Record deterministic tag and
branch responses. This PR changes tests only.

**Acceptance criteria**

- [ ] The same fixture inputs can exercise all supported public entry points
      offline. Expected data covers field names, types, omitted fields,
      counts, diagnostics, error classes, sink calls, exit status and file diffs.
      Normalize temporary paths and timings only.
- [ ] With App pinned to 1.0.0, Tools pinned to 1.2.0, both declaring
      `from: "1.0.0"` and tags 1.2.0 and 1.0.0, capture today's zero findings
      for App first and two for Tools first. Record the intended scoped result
      separately so the current behavior is never mistaken for the goal.
- [ ] Cases cover equal pins, explicit shared lockfiles, a missing lockfile,
      an active declaration beside a commented copy, and an exact pin before
      and after apply. The expected results are reviewed data, never regenerated
      automatically by the test run.
- [ ] A changed result field, an extra Git call or an unexpected file edit
      fails the relevant comparison with the fixture name and difference.

### E2 — Normalize a check request once

**Depends on** E1. Introduce `CheckRequest` and a per-run configuration snapshot
in the core. Translate legacy checker accessors into that value. Leave environment
parsing, GitHub publishing options, Danger callbacks and exit handling at the edges.

**Acceptance criteria**

- [ ] Tests cover Xcode alone, manifests with inferred or explicit lockfiles,
      resolved-only, missing sources and conflicting modes. Blank paths and
      invalid workers, rules or host lists yield the existing applicable errors.
- [ ] Equivalent options from the supported adapters yield equivalent core
      settings, including the default-on branch check and default-off exact
      check. Action-only inputs never become implicit Danger features.
- [ ] Two calls on the same checker can use different settings. Neither
      normalized input arrays nor results, errors or cache state leak across runs.
- [ ] Configuration failures happen before remote lookup or workspace edits.
      Existing public checker signatures and defaults still pass E1.

### E3 — Preserve active Swift declarations and their locations

**Depends on** E1. Extend `ManifestParser` with an occurrence-preserving read
of the original source. Return the parsed requirement and ranges for editable
literals together. Keep `get_packages` as the existing hash projection. Leave
the production writer alone in this PR.

**Acceptance criteria**

- [ ] Each active declaration is represented in source order, including
      duplicates. Commented calls, local paths and package-like text inside
      strings are excluded. Existing unsupported-syntax warnings remain visible.
- [ ] Fixtures cover nested comments, raw strings, interpolation, multiline
      calls, Unicode before the call, CRLF, exact pins, both range operators
      and major/minor shorthand. Document and test one offset convention.
- [ ] Slicing the original input at each range returns precisely the expected
      literal. A range retains both endpoints and its original operator.
- [ ] The v3 parser projection and warning callbacks pass the baseline suite
      without loading Swift or Xcode.

### E4 — Associate declarations with the lockfiles that supplied their pins

**Depends on** E2 and E3. Extend `PackageResolved.pins_from` through an internal
reader that retains file provenance. Build two explicit selection policies over
the same inventory. The v3 policy preserves the documented pooled lookup.
The proposed scoped policy is internal until V1.

**Acceptance criteria**

- [ ] With inferred adjacent lockfiles, the scoped policy binds App to 1.0.0
      and Tools to 1.2.0 in either order. Removing one file never causes that
      manifest to borrow the other manifest's pin.
- [ ] In scoped mode, explicit overrides form a shared pool. A unique match
      or identical pins can be used. Conflicting matches produce an ambiguity
      diagnostic naming the candidate files and no automatic edit. Never pair
      two path lists by position.
- [ ] v1 and newer lockfile layouts retain version and revision information.
      Missing, malformed and absent matching pins remain distinguishable.
      Tests cover strict and continuing callers.
- [ ] The v3 policy reproduces E1 for both input orders. Findings can later
      distinguish separate sources even when they share a remote.

### E5 — Collect remote data independently of evaluation

**Depends on** E4. In the new path, isolate lookup selection, per-run
memoization and branch I/O from evaluation. Reuse `GitOperations`,
`VersionTagFetcher` and `VersionTagsPersistentCache`. Return a snapshot of
values and failures. Keep caller-specific recovery in the coordinator.

**Acceptance criteria**

- [ ] Ignored dependencies, disabled checks and unresolved entries cause no
      lookups. Validate eligible hosts before contacting them, including
      branch requests. A blocked dependency never reaches Git.
- [ ] Shared identical requests fetch once. Different transports, branch names
      and tag versus branch requests stay distinct. A failed shared request is
      reported once to the v3 handler and traced to every affected source.
- [ ] Cold, warm and disabled caches produce the same findings for fixed
      remote data. Cover TTL zero, expiry, malformed entries and a failed
      fetch. Preserve the worker bound and deterministic result order.
- [ ] The snapshot exposes no transport credentials in public records or logs.
      Tests use recorded remotes and verify the existing retry and error paths.

### E6 — Evaluate requirements and repository policy as pure functions

**Depends on** E5. Extract version selection from `SpmChecker`. Reuse `Semver`,
`UpdateSeverity` and `RepositoryUpdateRules`. Evaluate a dependency against
its snapshot and policy to produce findings and diagnostics. Derive human
wording and command suggestions later.

**Acceptance criteria**

- [ ] A table of cases covers exact, next major, next minor, open and closed
      ranges, standalone version pins, branch heads and revision notices.
      Include equal and older tags, prereleases, invalid versions and a newer
      version inside a constraint alongside another above it.
- [ ] Apply severity and suppression consistently. Test `ignore-until` at its
      boundary, `allowed-updates` at each severity, and branch/revision
      exemptions. Suppressed findings never reach counts or the planner.
- [ ] Evaluation performs no file, network, environment, clock or logging
      operations. Identical inputs give identical results.
- [ ] **First milestone** — a test runs the scoped manifest path from files
      through evaluation in both orders. Exactly one minor finding belongs to
      App, Tools is current and the fake Git client records one tag request.
      The v3 policy still matches the two recorded baseline cases.

## Checker cutover

### E7 — Adapt Xcode and standalone lockfiles to the same inventory

**Depends on** E6. Use `XcodeProjectPackageReader` and `PackageResolved` to
populate the same dependency values. Keep source discovery specific to each
mode. Reuse the lookup and evaluation code without adding mode tests to it.

**Acceptance criteria**

- [ ] Xcode retains the lightweight reader, existing fallback and both
      workspace locations. Disjoint pins from the two locations remain
      available. Conflicting pins exercise both the legacy precedence and
      scoped ambiguity behavior.
- [ ] Resolved-only checks compare each file independently, even for a shared
      URL. Version pins retain `resolvedPin` and revision-only pins respect
      `check_revisions`. Preserve the existing suggested-command contract.
- [ ] Neither mode produces editable Swift declarations. The Action continues
      to reject `apply-updates` for these modes before checking.
- [ ] Tests load the core without Danger or Octokit and the manifest and
      resolved-only paths without `xcodeproj`.

### E8 — Switch the public checker to one engine

**Depends on** E7. Assemble `CheckResult` in a per-run coordinator. Adapt
`SpmChecker#check_for_updates`, `#check_manifests` and `#check_resolved` to
the coordinator. Provide the existing `SpmChecker::Result` view and an internal
way for adapters to consume the complete result. Keep callbacks at this boundary.

**Acceptance criteria**

- [ ] Run old and new paths against the same recorded snapshots in tests.
      Attach the comparison to the PR. Every difference has a specific fixture
      and explanation. No production request runs both engines.
- [ ] Direct callers retain string-keyed `updates` and `parse_warnings`,
      existing optional fields, warning messages, rescue classes and callback
      arguments. Default strict failures and opt-in recovery both work.
- [ ] The result distinguishes complete, incomplete, blocked and failed
      analysis independently of the number of findings. A deliberately
      ignored dependency is distinct from one the checker could not inspect.
- [ ] Remove the replaced checker loops, per-run instance caches, branch I/O
      in `SpmPackageContext` and test-only comparison runner after parity.
      Keep E1 expectations as regression tests. Update
      the [architecture guide](architecture.md) to show the actual call path.

## Integration adapters

### A1 — Move counts, completion and exit decisions out of the reporter

**Depends on** E8. Have `Action` consume the complete result. Compute the
threshold decision from findings and counts, then emit it after reporting.
Build `ReportPayload` once with explicit diagnostics and optional apply results.
Keep timings separate from analysis.

**Acceptance criteria**

- [ ] The failure decision can be tested without constructing `ActionReporter`.
      `any` counts branch and revision findings. Semantic thresholds use only
      classified updates. Warnings alone never trip an update threshold.
- [ ] Clean, warnings only, findings only, findings with incomplete analysis,
      blocked and failed runs have fixtures for outputs, annotations, summary
      and exit status. An incomplete run never claims all packages are current.
- [ ] Preserve `blocked`, `error-message`, count and JSON formats, including
      the existing distinction between early failures and reported checks.
      On a failed rewrite, successful edits are visible before the nonzero exit.
- [ ] Remove the Action's parallel missing-file accumulator and repeated
      severity calculation. Preserve the public sink configuration and payload
      accessors used by custom reporters.

### A2 — Align GitHub and Danger reporting

**Depends on** A1. Make `GithubIntegration` and the Danger plugin render the
same findings and diagnostics while retaining their own delivery behavior.
Share display data where it prevents drift. Leave Markdown layout, Octokit and
Danger APIs in their respective adapters.

**Acceptance criteria**

- [ ] On shared inputs, Ruby, Action JSON and Danger agree on repository,
      source, current value, candidate and reason. A grouped GitHub comment
      preserves which version pair belongs to which source.
- [ ] A clean PR run clears or posts success according to configuration.
      An incomplete run publishes diagnostics when enabled and never clears a
      report as clean. A non-PR tracking issue still works with `comment: false`
      and closes only on a complete clean run.
- [ ] Danger retains its public methods and accessors, warns once for a shared
      failed lookup, continues on handled malformed files and propagates policy
      errors. No new Action-only options appear in the Dangerfile API.
- [ ] Stubbed release-note failures and lookup limits affect enrichment only.
      Logs, summaries, comments, Danger warnings and both JSON outputs pass
      the same credential-redaction examples.

## Workspace changes

### P1 — Plan edits and resolver eligibility without writing files

**Depends on** E8. Introduce a pure `UpdatePlan` built from approved findings
and the original declarations. Carry the source, expected original text, literal
range, replacement, lockfile provenance, package identity and skip reason.
Use the following policy for the Action's automatic bump workflow.

| Finding | Manifest edit with apply enabled | Eligible for an adjacent lockfile refresh |
| --- | --- | --- |
| In-range version | Update the supported minimum literal | Yes, even when apply is off |
| Exact version with exact checks enabled | Replace the exact literal, including across majors | Only after a successful edit |
| Branch change | None | Yes |
| Revision notice or above-maximum finding | None | No |
| Suppressed, unresolved or ambiguous dependency | None | No |
| Xcode or standalone lockfile | None | No |

**Acceptance criteria**

- [ ] Table-driven tests cover each row with apply enabled and disabled.
      A single dependency with both in-range and above-maximum findings
      produces at most one eligible edit and one refresh.
- [ ] Duplicate active declarations either yield one logical update with all
      compatible edits or one explained skip. Overlapping edits, mismatched
      requirements and unsupported syntax cannot produce partial replacements.
- [ ] Planning twice produces identical operations and leaves the filesystem
      untouched. No operation depends on a rendered message or shell command.
- [ ] Direct `ManifestUpdater.rewrite` callers retain the existing range
      expansion capability. The narrower Action eligibility rule lives in
      the planner and has its own tests.

### P2 — Execute and verify the planned edits

**Depends on** P1 and A1. Switch `UpdateApplier` and `ManifestUpdater` to the
shared declaration representation. Verify source preconditions, construct the
new text in memory, reparse it for verification and replace each changed file
safely. Preserve the per-manifest failure boundary.

**Acceptance criteria**

- [ ] An active declaration next to an identical commented-out one changes
      only the active literal. Golden file comparisons cover Unicode, CRLF,
      comments, multiple edits and both range operators. File permissions
      survive replacement.
- [ ] If a file changes after planning, refuse the stale edits and identify
      the file. A failed validation or write leaves the original intact.
      Independent eligible manifests are still attempted.
- [ ] A repeat run with the desired literal already present produces no diff
      and no newly applied record. A failed or skipped exact edit cannot
      authorize a resolver operation.
- [ ] The Action reports applied, skipped and failed records consistently,
      preserves successful outputs on partial failure and exits nonzero for
      any failed manifest. Remove the redundant literal locator and URL scan
      once the legacy entry points use the shared reader.

### P3 — Expose ready-to-run lockfile operations

**Depends on** P2. Derive operations from the plan and actual apply results in
Ruby. Add a proposed `resolver-operations-json` Action output, an array of
data records containing workspace-relative manifest and lockfile paths and
package identity. Document its schema in `action.yml` and regenerate the
README tables. Keep `updates-json` and `applied-updates-json` stable.

**Acceptance criteria**

- [ ] The output contains no shell fragments, remote credentials or
      presentation fields. It is deterministic and deduplicated by manifest
      and package identity. Paths containing spaces survive serialization.
- [ ] The exact-pin case emits no operation before a successful rewrite and
      one afterward. Branch and in-range cases follow P1. Compare the
      supported cases against the existing cookbook filter in a fixture test.
- [ ] Output is empty for blocked reports, incomplete analysis, failed apply
      batches and unsupported source modes. Explicit lockfile overrides stay
      reportable but cannot generate an adjacent refresh. Explain that
      limitation in the summary. Preserve existing early-error behavior.
- [ ] While v3 pools pins, require each planned refresh to agree with its
      own adjacent pin. If a pooled value came from another project and
      conflicts with that pin, emit a diagnostic and no resolver operations
      for the batch. Test both orders of the E1 fixture.
- [ ] The composite Action wiring spec and hosted fixture check the new output.
      Normal Action checks still never invoke Swift, create a lockfile or open
      a bump PR. Publish the new output in a minor release before W3 points
      user workflows at it.

## Workflows and documentation

### W1 — Make the examples executable

**Depends on** nothing. Establish canonical consumer examples under
`examples/` for a basic check, a fork-aware PR check, a scheduled tracking
issue, an automatic bump and a Dangerfile. Start with today's supported
behavior. Extend the existing README table generation pattern in the
`Rakefile` to check generated excerpts and links.

**Acceptance criteria**

- [ ] Each complete workflow has one canonical YAML file. CI runs
      `actionlint` on these files explicitly and checks names against
      `action.yml`. The Dangerfile loads with the supported plugin in a fixture.
- [ ] CI runs the check steps on fixture projects using the local Action in
      place of the published reference. A test verifies that this substitution
      leaves inputs unchanged. Stub publishers and PR creation for these cases.
- [ ] Running generation twice leaves identical Markdown. An edited generated
      block, stale link or unsupported example input fails CI with the source
      file and regeneration command. The existing README table check stays green.

### W2 — Give each trigger a single owner

**Depends on** W1. Consolidate setup choices in the example index and link to
it from the README agent prompt, cookbook, Danger README and security guide.
Keep runtime reuse, permissions and cache guidance beside the relevant examples.

**Acceptance criteria**

- [ ] A fixture matrix covers same-repository PRs, fork PRs, scheduled runs
      and manual dispatch. Each selected source is checked once per event.
      Danger can handle same-repository PRs while the Action covers forks.
- [ ] Fork checks use the read-only job with checkout credential persistence
      and commenting disabled, host restrictions and private dependencies
      excluded. Publishing and mutation have separate trusted jobs. A
      privileged Danger example loads its Ruby files from a trusted checkout.
- [ ] Examples specify one owner per PR comment and one tracking issue owner.
      Separate runs retain their own summaries and do not claim to aggregate
      results. Fixtures verify the clean and incomplete cases with a fake sink.
- [ ] v3 private-lookup examples explicitly disable persistent caching.
      Test setup reuse across manifest, resolved-only and Xcode invocations,
      including a missing Xcode bundle. The agent prompt points to these
      examples instead of repeating the decision rules.

### W3 — Consume the resolver operations in the bump workflow

**Depends on** W2 and the minor release containing P3. Replace the cookbook's
two-array filter in the canonical example. The trusted workflow should only
validate operation records, invoke Swift with separate arguments, verify the
result and hand successful changes to the existing PR step.

**Acceptance criteria**

- [ ] A scheduled run and a manual run on the default branch select the
      intended checkout. Other refs and PR events cannot enter the bump job.
      The example declares the minimum compatible Action version.
- [ ] With a fake Swift executable, assert the working path, package identity,
      order and number of calls for every P1 row. Reject malformed data,
      paths outside the checkout and mismatched lockfile locations before
      invoking Swift. No shell command is reconstructed from a report.
- [ ] A trusted integration fixture with local tagged packages moves an exact
      requirement and its adjacent pin together. A branch refresh changes the
      pin without editing the manifest. Rerunning after success leaves no diff.
- [ ] A failed check, failed write, empty operation list, failed resolution,
      unexpected diff or unchanged workspace never reaches PR creation. Only
      expected files are staged. Repeated runs target the same bot branch.

## Release operations

Keep one version for the gems and Action. Exercise the release process in
disposable repositories with stubbed registries and GitHub responses. Tests
must never publish packages, change real tags or send release announcements.

### R1 — Publish documentation corrections independently

**Depends on** nothing. Adapt `.github/workflows/docs.yml` and the maintenance
guide so reviewed documentation corrections can reach Pages without a package
release. Keep one latest site. Distinguish documentation for released behavior
from examples that require an upcoming version.

**Acceptance criteria**

- [ ] A rehearsal publishes a documentation-only change to a local build
      destination with no version, lockfile, tag, gem or Marketplace changes.
      The source version is visible and unreleased examples stay out of the
      stable guides.
- [ ] The core, Danger and Action sites build with working cross-links,
      migration guides and released examples. Keep the existing YARD and
      generated-table checks.
- [ ] A failed build leaves the existing deployment intact. A documented
      retry can rebuild the same reviewed revision.

### R2 — Prepare a release PR before creating an exact tag

**Depends on** nothing. Separate version preparation from tagging in the
`Rakefile` and update the maintainer procedure. A single preparation command
should produce the reviewable bump and release PR details. Tag creation is a
separate post-merge operation against the tested commit.

**Acceptance criteria**

- [ ] In a disposable checkout, prepare a higher valid version. Both gemspecs,
      the plugin dependency, committed lockfiles and version-specific examples
      agree. Build both gems and the frozen Action bundle before tagging.
- [ ] Invalid versions, a dirty tree, the wrong release line or a failed lock
      refresh do not produce a tag or partial release commit. Recovery leaves
      unrelated changes untouched.
- [ ] Review edits and both merge and squash strategies are rehearsed. Tag
      creation selects the verified merged commit, checks version and CI
      evidence, and refuses a conflicting tag or an inconclusive remote lookup.
      Retrying the same tag and commit is a no-op.
- [ ] The new procedure describes exactly how the tag starts publication.
      Exercise the chosen trigger end to end in a test repository. Retire the
      pre-review tagging and retagging instructions at the same time.

### R3 — Make gem publication resumable

**Depends on** R2. Refactor the decisions in `.github/workflows/push_gem.yml`
into testable steps. Keep the existing trusted publication setup and separate
per-gem bundles. Publish core first and confirm availability before the plugin.

**Acceptance criteria**

- [ ] Stub registry states for neither gem, core only, both gems and an
      inconsistent plugin-only state. Verify the exact calls made in each
      case. Stop with recovery instructions on inconsistent state.
- [ ] An unavailable registry or invalid response cannot be mistaken for an
      unpublished version. Bound retries and report the failing step.
- [ ] Simulate a plugin failure after core succeeds. A retry skips the live
      core, verifies the plugin dependency and publishes only the missing gem.
      Both publication steps work with isolated credentials.
- [ ] A mismatched version or tag fails before either publish step. The
      floating tag stays unchanged during publication and on every failure.

### R4 — Promote one verified release

**Depends on** R3. Consolidate promotion checks in
`.github/workflows/move_major_tag.yml` for published releases and manual retries.
Retain the maintainer's Marketplace review step. Document the release sequence
and recovery actions in one place.

**Acceptance criteria**

- [ ] Both triggers check the same exact tag, stable published GitHub release,
      target commit, release line and availability of both gem versions.
      Drafts, prereleases, missing packages and stale retries cannot advance
      or roll back the floating tag.
- [ ] Simulate concurrent releases. The newest eligible version wins. A repeat
      of a completed promotion does nothing. No exact tag is moved.
- [ ] Rehearse preparation through promotion on disposable refs, including
      recovery after a registry timeout and a missed release event. Verify
      the exact and floating refs resolve to the same commit, then run the
      fixture Action from that checkout.
- [ ] The maintenance and architecture guides agree on the order, manual
      Marketplace step and retry entry point. Historical releases retain
      their documented maintenance path.

## Major-version cutover

The changes below are proposed defaults to review against the fixture results.
They belong on the v4 release line. Keep the last compatible v3 commit available
for maintenance and prevent the changed code from being released under `v3`.

### V1 — Enable scoped resolution and document the migration

**Depends on** A2, P3, W3 and R4. Enable E4's scoped policy for the three core
entry points and their adapters. Update the release-major guard and start the
v4 migration guide in the same PR. Remove the pooled default from the v4
implementation after saving the approved comparisons.

**Acceptance criteria**

- [ ] Run E6's two-order case through direct Ruby, Danger and the root Action.
      Each reports App alone. Reversing inputs preserves the set of findings
      and diagnostics and keeps the lookup count at one.
- [ ] An explicitly shared lockfile still works. Conflicting explicit pins or
      Xcode candidate pins produce an incomplete result, name the relevant
      files and prevent automatic edits for the affected dependency. Document
      how to select one lockfile or run separate manifest groups.
- [ ] A missing adjacent file follows the configured missing-file policy.
      A missing matching pin cannot borrow a value from an unrelated project.
      Incomplete checks never render as clean. Intentionally ignored
      dependencies do not make the result incomplete.
- [ ] The migration guide compares old and new outcomes and includes examples
      for projects relying on merged pins. The release guard rejects v3 tags
      on this line. The existing `v3` tag and maintenance path remain usable.

### V2 — Make persistent caching opt-in and verify the v4 candidate

**Depends on** V1 and R1. Align the `cache-version-tags` default in
`action.yml`, Action input parsing, tests and generated documentation. Keep
per-run memoization and existing TTL controls. Complete the migration guide
and link it from the relevant docs layers.

**Acceptance criteria**

- [ ] With the input omitted or false, no persistent tag cache is prepared,
      restored or saved. Explicit opt-in with a positive TTL restores the
      supported path. TTL zero disables persistence even when opted in.
      In-process deduplication works in all cases.
- [ ] Rehearse cache-on, cache-off and repeated invocations in one job.
      Identical remote snapshots produce identical results. Document the
      existing-cache cleanup process and keep private lookups out of the
      shared cache examples.
- [ ] Run the examples, hosted E2E jobs, gem builds and release rehearsal
      against the candidate commit. Compare with the last v3 fixtures.
      Every changed default, diagnostic or output has a migration entry.
- [ ] Verify that the root Action and both gems still work with the supported
      Ruby versions and that a v3 consumer can stay pinned. The release PR
      uses R2–R4 separately after review. Merging this PR does not publish v4.

## Verification and recovery

For **every PR**, follow [AGENTS.md](../AGENTS.md) and verify the exit status
of each command. A passing final command cannot mask a failed lint check.

```sh
bundle exec rubocop --format simple
bundle exec reek --format text
bundle exec rspec
```

Run the additional checks for the affected boundary. Use the existing
[CI matrix](../.github/workflows/lint_and_test.yml) and
[E2E fixtures](../.github/workflows/e2e.yml) as the starting point.

| Boundary | Additional evidence |
| --- | --- |
| Core | `BUNDLE_GEMFILE=gems/spm_version_updates/Gemfile bundle exec rspec spec/core`, optional-Xcode load check and the E1 comparison cases |
| Action and Danger | Action metadata validation, wiring specs, `bundle exec rake spec_docs`, supported Ruby matrix and matching hosted E2E scenarios |
| Docs and examples | `bundle exec rake docs docs:check docs:tables:check`, example checks from W1 and review of generated changes |
| Release | Both gem builds, frozen Action install, disposable remote and recorded publication-state transitions |

Record intentional differences with the fixture, before/after behavior,
affected consumer and release line. Keep unrelated cases unchanged. Review
the compatibility results and any outstanding review findings before merging
each change.

| Failure point | Recovery |
| --- | --- |
| Before E8 | The public checker still uses the current path. Correct the new implementation against the recorded fixtures. |
| After a consumer switches | Revert the switch and dependent changes in reverse order on the affected development line. Retain the fixtures and public contracts. |
| After a partial workspace update | Report the changed files and failures. Stop the bump workflow before PR creation and retry from a fresh checkout. |
| During publication | Resume at the first unverified step with the same exact tag. For a defective published artifact, prepare a new patch version. |
| After the v4 cutover | Consumers can pin the last compatible v3 release. Keep the v3 line available for fixes and leave published exact tags intact. |

The refactor is complete when one engine owns dependency decisions, one parser
supplies editable locations, one policy selects resolver work and the tested
examples contain no independent eligibility rules. Retire transitional code
when its consumer switches. Keep the public compatibility adapters and the
regression fixtures.
