# frozen_string_literal: true

require_relative "git_operations"

# Carries normalized package facts through version, branch, and revision checks.
SpmPackageContext = Struct.new(
  :cache_key,
  :kind,
  :name,
  :normalized_url,
  :repository_url,
  :persistent_cache_key,
  :requirement,
  :resolved_version,
  :source,
  :selection,
  keyword_init: true
) {
  def tag_lookup
    [cache_key, repository_url, persistent_cache_key]
  end

  def excluded?(request)
    request.options[:ignore_repos].include?(normalized_url) || !request.enabled?(kind)
  end

  def branch?
    kind == "branch"
  end

  def request_key
    branch? ? [cache_key, branch] : cache_key
  end

  def branch
    requirement["branch"]
  end

  def display_url
    CredentialRedactor.redact(repository_url)
  end

  def missing_issue
    [selection.reason, missing_message]
  end

  def missing_message
    return "Conflicting pins for #{name} in #{selection.paths.join(', ')}" if selection.reason == :ambiguous_pin

    "Unable to locate the current version for #{name} (#{display_url})"
  end

  def validate_host!(allowed)
    return if allowed.empty?

    host = GitOperations.host(repository_url)
    return if allowed.include?(host)

    disallowed!(host || "unknown host", allowed)
  end

  def disallowed!(host, allowed)
    origin = source ? " from #{source}" : ""
    message = "Repository host #{host.inspect} for #{name}#{origin} is not allowed by allow-hosts (allowed: #{allowed.join(', ')})"
    raise(SpmChecker::DisallowedRepositoryHost, message)
  end

  def source_line
    "Source: #{source}" if source
  end

  def source_suffix
    source ? " (#{source})" : ""
  end
}
