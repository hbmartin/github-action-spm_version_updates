# frozen_string_literal: true

require_relative "repository_update_rules"
require_relative "semver"
require_relative "update_severity"
require_relative "upgrade_suggestion"

module SpmVersionUpdates
  # A decision about a particular dependency. The v3 hash is a projection.
  Finding = Data.define(:package, :type, :available, :note) {
    def current
      package.resolved_version.to_s
    end

    def severity
      UpdateSeverity.for_versions(current, available) if RepositoryUpdateRules::SEMANTIC_TYPES.include?(type)
    end

    def facts
      { type:, current_version: current, available_version: available, normalized_url: package.normalized_url }
    end

    def record
      url = package.display_url
      facts.merge(UpgradeSuggestion.fields(package, available, type))
        .merge(package: package.name,
               source: package.source,
               repository_url: url,
               normalized_url: GitOperations.trim_repo_url(url),
               note:,
               message:)
        .compact.transform_keys(&:to_s).freeze
    end

    def message
      name = package.name
      case type
      when "revision" then "#{name} is pinned to a revision (#{current}); latest tagged version is #{available}"
      when "branch" then "Newer commit available for #{name} (#{package.branch}): #{available}"
      when "above_maximum" then "Newest version of #{name}: #{available} (but this package is configured up to the next #{limit} version)"
      else version_message
      end
    end

    def version_message
      suffix = package.kind == "exactVersion" ? " (but this package is set to exact version #{current})" : ""
      "Newer version of #{package.name}: #{available}#{suffix}"
    end

    def limit
      { "upToNextMajorVersion" => "major", "upToNextMinorVersion" => "minor" }
        .fetch(package.kind) { Semver.new(package.requirement.fetch("maximumVersion")) }
    end
  }

  # Compares a single pinned dependency with immutable remote facts.
  # @api private
  class Evaluator
    NOTES = {
      "exactVersion" => "exact version",
      "upToNextMajorVersion" => "up to next major",
      "upToNextMinorVersion" => "up to next minor",
      "versionRange" => "version range",
      "resolvedPin" => "resolved pin"
    }.freeze

    def initialize(package, options)
      @package = package
      @options = options
    end

    def evaluate(remote)
      candidates(remote).reject { |finding| @options[:repository_update_rules].suppressed?(finding.facts) }
    end

    private

    attr_reader :package

    def candidates(remote)
      return branch_changes(remote) if package.branch?

      tag_changes(@options[:report_pre_releases] ? remote : remote.reject(&:pre))
    end

    def tag_changes(tags)
      return [] if tags.empty?
      return [finding("revision", tags.first, "revision pin")] if package.kind == "revision"

      version_changes(tags)
    end

    def branch_changes(head)
      return [] unless head && head != package.resolved_version

      [finding("branch", head, "branch: #{package.branch}")]
    end

    def version_changes(tags)
      kind = package.kind
      raise(ArgumentError, "Not processing dependency rule '#{kind}' for #{package.name} (#{package.display_url})") unless NOTES.key?(kind)

      newer = tags.take_while { |version| version > current }
      latest_versions(newer)
    end

    def latest_versions(newer)
      latest = newer.first
      candidate = newer.find { |version| within_limit?(version) }
      above = latest if @options[:report_above_maximum] && latest != candidate
      [version_finding(candidate), above_finding(above)].compact
    end

    def version_finding(candidate)
      finding("version", candidate, NOTES.fetch(package.kind)) if candidate
    end

    def above_finding(candidate)
      finding("above_maximum", candidate, "above configured maximum") if candidate
    end

    def finding(type, candidate, note)
      Finding.new(package, type, candidate.to_s, note)
    end

    def current
      value = package.resolved_version
      @current ||= Semver.new(value)
    rescue ArgumentError => error
      raise(ArgumentError, "Unable to extract semver from #{value} for #{package.name} (#{error})")
    end

    def within_limit?(version)
      case package.kind
      when "versionRange" then version < maximum
      when "upToNextMajorVersion" then same_major?(version)
      when "upToNextMinorVersion" then same_minor?(version)
      else true
      end
    end

    def same_minor?(version)
      same_major?(version) && version.minor == current.minor
    end

    def same_major?(version)
      version.major == current.major
    end

    def maximum
      @maximum ||= Semver.new(package.requirement.fetch("maximumVersion"))
    end
  end
end
