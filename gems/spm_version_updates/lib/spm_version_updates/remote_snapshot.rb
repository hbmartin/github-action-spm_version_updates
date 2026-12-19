# frozen_string_literal: true

require_relative "version_tag_fetcher"
require_relative "version_tags_persistent_cache"

module SpmVersionUpdates
  # Collects deduplicated remote facts before any version comparisons.
  # @api private
  class RemoteSnapshot
    def self.head(package)
      GitOperations.branch_last_commit(package.repository_url, package.branch)
    end

    def initialize(options)
      @options = options
    end

    def fetch(packages)
      branches, tags = packages.uniq(&:request_key).partition(&:branch?)
      values, failures = fetch_tags(tags)
      branches.each { |package| fetch_branch(package, values, failures) }
      [values.freeze, failures.freeze]
    end

    private

    def fetch_tags(tags)
      return [{}, {}] if tags.empty?

      VersionTagFetcher.call(
        tags.map(&:tag_lookup),
        worker_limit: @options[:version_lookup_workers],
        persistent_cache: cache,
        raise_on_error: !@options[:lookup_failure_handler]
      )
    end

    def cache
      VersionTagsPersistentCache.new(directory: @options[:version_tags_cache_dir], ttl_seconds: @options[:version_tags_cache_ttl_seconds])
    end

    def fetch_branch(package, values, failures)
      key = package.request_key
      values[key] = self.class.head(package)
    rescue GitOperations::LsRemoteError => error
      raise unless @options[:lookup_failure_handler]

      failures[key] = error
    end
  end
end
