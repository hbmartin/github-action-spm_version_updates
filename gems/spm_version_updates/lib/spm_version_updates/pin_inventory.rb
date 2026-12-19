# frozen_string_literal: true

require_relative "manifest_parser"
require_relative "package_resolved"

module SpmVersionUpdates
  # One pin and the lockfile that supplied it.
  # @api private
  ResolvedPin = Data.define(:path, :url, :version, :revision) {
    def state
      [version, revision]
    end

    def value
      version || revision
    end

    def key
      GitOperations.trim_repo_url(url)
    end

    def pair
      [key, { "repository_url" => url, "requirement" => requirement }]
    end

    def requirement
      version ? { "kind" => "resolvedPin", "version" => version } : { "kind" => "revision", "revision" => revision }
    end
  }

  # Selection and provenance for a single declaration.
  # @api private
  PinSelection = Data.define(:pin, :paths, :reason, :adjacent) {
    def adjacent?
      adjacent && adjacent.value == pin&.value
    end
  }

  # Maps lockfiles to pins without discarding conflicting resolutions.
  # @api private
  class PinInventory
    def self.read(path)
      PackageResolved.pins_from(path).map { |item|
        ResolvedPin.new(path, *item.values_at("repository_url", "version", "revision"))
      }
    end

    def self.select_pin(candidates, local, policy)
      paths = candidates.map(&:path).uniq
      issue = issue_for(candidates, policy)
      PinSelection.new(issue ? nil : candidates.last, paths, issue, local)
    end

    def self.issue_for(candidates, policy)
      return :missing_pin unless candidates.last&.value
      return if candidates.map(&:state).uniq.one?

      { scoped: :ambiguous_pin }[policy]
    end

    def initialize(pins, policy: :pooled)
      @by_key = pins.group_by(&:key)
      @policy = policy
    end

    def resolve(key, adjacent: nil)
      matches = @by_key.fetch(key, [])
      local = matches.select { |pin| pin.path == adjacent }
      candidates = choose(adjacent, local, matches)
      self.class.select_pin(candidates, local.last, @policy)
    end

    private

    def choose(adjacent, local, matches)
      @policy == :scoped && !adjacent.to_s.empty? ? local : matches
    end
  end
end
