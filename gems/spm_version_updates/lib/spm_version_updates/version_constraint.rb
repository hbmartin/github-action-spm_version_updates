# frozen_string_literal: true

require_relative "semver"

module SpmVersionUpdates
  # A pin must satisfy the declaration. Exact pins may then move to any newer tag.
  class VersionConstraint
    def initialize(package)
      @package = package
      @kind = package.kind
    end

    def validate_pin(pin)
      return if @kind == "resolvedPin" || matches?(pin)

      raise(ArgumentError, "Pin #{pin} for #{@package.name} does not satisfy the declared requirement")
    end

    def allows_update?(version)
      case @kind
      when "versionRange" then version < maximum
      when "upToNextMajorVersion" then same_major?(version)
      when "upToNextMinorVersion" then same_minor?(version)
      else true
      end
    end

    private

    def matches?(pin)
      return pin == bound("version") if @kind == "exactVersion"

      allows_update?(pin) && pin >= minimum
    end

    def same_minor?(version)
      same_major?(version) && version.minor == minimum.minor
    end

    def same_major?(version)
      version.major == minimum.major
    end

    def minimum
      @minimum ||= bound("minimumVersion")
    end

    def maximum
      @maximum ||= bound("maximumVersion")
    end

    def bound(field)
      Semver.new(@package.requirement[field])
    rescue ArgumentError
      raise(ArgumentError, "Invalid or missing #{field} for #{@package.name}")
    end
  end
end
