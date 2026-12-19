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
      adjacent == pin&.path && !adjacent.to_s.empty?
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

    def self.select_pin(candidates, adjacent)
      paths = candidates.map(&:path).uniq.sort
      issue = issue_for(candidates)
      selected = candidates.first unless issue
      PinSelection.new(selected, paths, issue, adjacent)
    end

    def self.issue_for(candidates)
      return :ambiguous_pin if candidates.map(&:state).uniq.size > 1

      :missing_pin unless candidates.first&.value
    end

    def initialize(pins)
      @by_key = pins.group_by(&:key)
    end

    def resolve(key, adjacent: nil)
      candidates = @by_key.fetch(key, [])
      candidates = candidates.select { |pin| pin.path == adjacent } if adjacent
      self.class.select_pin(candidates, adjacent)
    end
  end
end
