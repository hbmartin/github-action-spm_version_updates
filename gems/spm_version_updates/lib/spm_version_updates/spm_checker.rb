# frozen_string_literal: true

require_relative "analysis"
require_relative "credential_redactor"
require_relative "errors"
require_relative "git_operations"
require_relative "manifest_parser"
require_relative "package_resolved"
require_relative "parse_warning"
require_relative "repository_update_rules"
require_relative "semver"
require_relative "spm_package_context"
require_relative "upgrade_suggestion"
require_relative "version_tag_fetcher"
require_relative "version_tags_persistent_cache"
require_relative "xcode_parser"

# Core SPM version checking logic (migrated from Danger plugin)
class SpmChecker
  DEFAULT_VERSION_LOOKUP_WORKERS = 4

  # Raised when allow-hosts blocks a repository before git is contacted.
  class DisallowedRepositoryHost < SpmVersionUpdates::PolicyError; end

  # Structured result from one checker run. Parse warnings stay separate from
  # update records so counts and fail-on thresholds only consider real updates.
  class Result
    attr_reader :updates, :parse_warnings, :analysis

    def initialize(updates:, parse_warnings:, analysis: nil)
      @analysis = analysis
      @updates = normalize_records(updates)
      @parse_warnings = normalize_records(parse_warnings)
    end

    private

    def normalize_records(records)
      Array(records).map { |record| record.to_h.transform_keys(&:to_s).compact.freeze }
        .freeze
    end
  end

  attr_reader :version_lookup_workers

  attr_accessor :allow_hosts,
                :check_branches,
                :check_revisions,
                :check_when_exact,
                :ignore_repos,
                :repository_update_rules,
                :report_above_maximum,
                :report_pre_releases,
                :version_tags_cache_dir,
                :version_tags_cache_ttl_seconds

  # Optional callable `(package, error)` invoked instead of raising when a git
  # lookup fails, so callers like the Danger plugin can warn and keep checking
  # the remaining packages. When nil (the default), lookup failures raise one
  # combined GitOperations::LsRemoteError exactly as before.
  attr_accessor :lookup_failure_handler

  # Optional callable `(resolved_path, error)` invoked instead of raising when a
  # Package.resolved file is malformed; the file is skipped. When nil (the
  # default), PackageResolved::MalformedFileError is raised.
  attr_accessor :malformed_resolved_handler

  # Optional callable `(missing_paths)` invoked instead of raising when expected
  # Package.resolved files are missing. Missing paths are dropped and packages
  # without a resolved version keep the existing "Unable to locate..." behavior:
  # no warning record is created and no version tags are fetched for them.
  attr_accessor :missing_resolved_handler

  def self.redact_credentials(value)
    CredentialRedactor.redact(value)
  end

  def initialize
    @check_when_exact = @check_revisions = @report_above_maximum = @report_pre_releases = false
    @check_branches = true
    @lookup_failure_handler = @malformed_resolved_handler = @missing_resolved_handler = nil
    @ignore_repos = []
    @repository_update_rules = RepositoryUpdateRules.empty
    @allow_hosts = []
    @version_lookup_workers = DEFAULT_VERSION_LOOKUP_WORKERS
    @version_tags_cache_dir = nil
    @version_tags_cache_ttl_seconds = VersionTagsPersistentCache::DEFAULT_TTL_SECONDS
  end

  def version_lookup_workers=(value)
    workers = Integer(value.to_s, 10, exception: false)
    raise(SpmVersionUpdates::ConfigurationError, "version_lookup_workers must be a positive integer") unless workers && workers >= 1

    @version_lookup_workers = workers
  end

  # Check for SPM updates using an Xcode project as the source of dependencies.
  #
  # @param   [String] xcodeproj_path The path to your Xcode project
  # @return  [Result] Structured update records and parse warnings
  def check_for_updates(xcodeproj_path)
    run(:xcode, xcodeproj_path)
  end

  # Check declared dependencies using adjacent or explicit lockfiles.
  def check_manifests(manifest_paths, resolved_paths = nil)
    run(:manifest, manifest_paths, resolved_paths)
  end

  # Check each standalone lockfile independently.
  def check_resolved(resolved_paths)
    run(:resolved, resolved_paths)
  end

  private

  def run(mode, sources, overrides = nil)
    request = SpmVersionUpdates::CheckRequest.build(self, mode, sources:, overrides:)
    analysis = SpmVersionUpdates::Analysis.new(request).call
    report(analysis)
    Result.new(updates: analysis.records, parse_warnings: analysis.warnings, analysis:)
  end

  def report(analysis)
    report_gaps(analysis)
    analysis.findings.each { |finding| puts("WARNING: #{finding.message}#{finding.package.source_suffix}") }
  end

  def report_gaps(analysis)
    analysis.diagnostics.each { |gap| puts("WARNING: #{gap.record['message']}") }
    analysis.warnings.each { |warning| puts("WARNING: #{warning['message']}") }
  end
end
