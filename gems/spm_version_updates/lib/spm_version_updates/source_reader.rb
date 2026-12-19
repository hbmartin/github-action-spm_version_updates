# frozen_string_literal: true

require_relative "parse_warning"
require_relative "pin_inventory"
require_relative "spm_package_context"
require_relative "version_tags_persistent_cache"
require_relative "xcode_parser"

module SpmVersionUpdates
  # Repository requirements from one source and the pins in its resolution scope.
  # @api private
  Source = Data.define(:path, :packages, :inventory, :adjacent) {
    def dependencies
      packages.filter_map { |key, entry|
        requirement = entry["requirement"]
        dependency(key, entry["repository_url"], requirement) if requirement
      }
    end

    def dependency(key, url, requirement)
      selection = inventory.resolve(key, adjacent:)
      SpmPackageContext.new(
        cache_key: "#{key}\n#{url}",
        kind: requirement["kind"],
        name: GitOperations.repo_name(key),
        normalized_url: key,
        repository_url: url,
        persistent_cache_key: VersionTagsPersistentCache.cache_key(key, url),
        requirement:,
        resolved_version: selection.pin&.value,
        source: path,
        selection:
      ).freeze
    end
  }

  # A recoverable gap in the dependency inventory or remote responses.
  Diagnostic = Data.define(:reason, :source, :message) {
    def record
      { "reason" => reason.to_s, "source" => source, "message" => CredentialRedactor.redact(message) }.compact
    end
  }

  # Reads each manifest and lockfile once per invocation.
  # @api private
  class SourceReader
    attr_reader :documents, :warnings, :diagnostics

    def initialize(request, policy)
      @request = request
      @policy = policy
      @documents = {}
      @warnings = []
      @diagnostics = []
    end

    def read
      paths = @request.sources
      case @request.mode
      when :manifest then manifests(paths)
      when :resolved then existing(paths).map { |path| standalone(path) }
      when :xcode then [xcode(paths.first)]
      end
    end

    private

    def manifests(paths)
      inventory = inventory_for(existing(lockfiles(paths)))
      paths.map { |path| manifest(path, inventory) }
    end

    def lockfiles(paths)
      return @request.overrides unless inferred?

      paths.map { |path| ManifestParser.default_resolved_path(path) }
    end

    def inferred?
      @request.overrides.empty?
    end

    def manifest(path, inventory)
      document = ManifestParser.read(path) { |skip| @warnings << ParseWarning.record(**skip, source: path) }
      @documents[path] = document
      adjacent = ManifestParser.default_resolved_path(path) if inferred?
      Source.new(path, document.packages, inventory, adjacent)
    end

    def standalone(path)
      pins = read_pins(path)
      packages = pins.to_h(&:pair)
      Source.new(path, packages, PinInventory.new(pins, policy: @policy), nil)
    end

    def xcode(path)
      packages = XcodeParser.get_packages(path)
      pins = XcodeParser.resolved_paths(path).flat_map { |lock| read_pins(lock) }
      check_project(path, packages, pins)
      Source.new(nil, packages, PinInventory.new(pins, policy: @policy), nil)
    end

    def check_project(path, packages, pins)
      return unless packages.empty? && pins.any?

      message = "No XCRemoteSwiftPackageReference entries were found in #{path}, but Package.resolved contains resolved packages. " \
                "If dependencies are declared in Package.swift files, use package-manifest-paths instead."
      @diagnostics << Diagnostic.new(:empty_project, path, message)
    end

    def inventory_for(paths)
      PinInventory.new(paths.uniq.flat_map { |path| read_pins(path) }, policy: @policy)
    end

    def existing(paths)
      present, missing = paths.partition { |path| File.exist?(path) }
      report_missing(missing) unless missing.empty?
      present
    end

    def report_missing(missing)
      handler = @request.options[:missing_resolved_handler]
      raise(ManifestParser::CouldNotFindResolvedFile, missing.join(", ")) unless handler

      handler.call(missing)
      missing.each { |path|
        @diagnostics << Diagnostic.new(:missing_resolved, path, "Package.resolved was not found; dependencies from this source may be skipped.")
      }
    end

    def read_pins(path)
      PinInventory.read(path)
    rescue PackageResolved::MalformedFileError => error
      malformed(path, error)
      []
    end

    def malformed(path, error)
      handler = @request.options[:malformed_resolved_handler]
      raise(error) unless handler

      handler.call(path, error)
      @diagnostics << Diagnostic.new(:malformed_resolved, path, error.message)
    end
  end
end
