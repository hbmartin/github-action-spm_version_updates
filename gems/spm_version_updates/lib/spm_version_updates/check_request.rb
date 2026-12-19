# frozen_string_literal: true

require_relative "allow_host_normalizer"
require_relative "errors"

module SpmVersionUpdates
  # A snapshot of the caller's settings. No per-run data is stored on the caller.
  # @api private
  CheckRequest = Data.define(:mode, :sources, :overrides, :options) {
    def self.build(checker, mode, **inputs)
      paths = clean_paths(inputs.fetch(:sources))
      raise(ConfigurationError, "package-resolved-paths must be set") if mode == :resolved && paths.empty?

      new(mode, paths, clean_paths(inputs[:overrides]), settings(checker))
    end

    def self.clean_paths(paths)
      Array(paths).map { |path| path.to_s.dup.freeze }
        .reject(&:empty?).freeze
    end

    def self.settings(checker)
      flags = %i(
        check_branches
        check_revisions
        check_when_exact
        report_above_maximum
        report_pre_releases
        version_lookup_workers
        version_tags_cache_dir
        version_tags_cache_ttl_seconds
        repository_update_rules
        missing_resolved_handler
        malformed_resolved_handler
        lookup_failure_handler
      )
      ignored = Array(checker.ignore_repos).map { |url| GitOperations.trim_repo_url(url) }
      flags.to_h { |key| [key, checker.public_send(key)] }
        .merge(allow_hosts: hosts(checker.allow_hosts), ignore_repos: ignored.freeze).freeze
    end

    def self.hosts(entries)
      configured = AllowHostNormalizer.configured_entries(entries)
      hosts = configured.filter_map { |entry| AllowHostNormalizer.normalize(entry) }
      raise(ConfigurationError, "allow-hosts was configured, but no entries could be parsed as hostnames") if configured.any? && hosts.empty?

      hosts.freeze
    end

    def enabled?(kind)
      {
        "branch" => options[:check_branches],
        "revision" => options[:check_revisions],
        "exactVersion" => options[:check_when_exact]
      }.fetch(kind, true)
    end
  }
end
