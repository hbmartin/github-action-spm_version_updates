# frozen_string_literal: true

require "pathname"
require "spm_version_updates/manifest_updater"

# Plan edits and lockfile work from a single analysis before changing any files.
class UpdatePlan
  # A candidate resolver request with provenance from the source inventory.
  Candidate = Data.define(:finding, :workspace) {
    def package
      finding.package
    end

    def source
      package.source
    end

    def eligible?(applied)
      type = finding.type
      return true if type == "branch"
      return false unless type == "version"
      return true unless package.kind == "exactVersion"

      applied.include?(finding.record)
    end

    def consistent?(documents)
      key = package.normalized_url
      matches = documents.fetch(source).declarations.select { |item| item.key == key }
      matches.any? && matches.all? { |item| !item.reason && item.literal.requirement == package.requirement }
    end

    def operation
      manifest = relative(source)
      lockfile = relative(package.selection.pin.path)
      identity = UpgradeSuggestion.identity(package.normalized_url)
      return unless manifest && lockfile && identity.match?(/\A[a-z0-9][a-z0-9_.-]*\z/)

      { "manifest" => manifest, "lockfile" => lockfile, "package_identity" => identity }
    end

    def relative(path)
      relative = Pathname.new(path).expand_path(workspace).relative_path_from(workspace)
      relative.to_s unless relative.each_filename.first == ".." || path.match?(/[\r\n]/)
    end
  }

  # Group version records by manifest while preserving other findings as skips.
  class Edits
    attr_reader :groups, :skipped

    def self.skip_reason(record)
      type = record["type"]
      return "no-source" if record["source"].to_s.empty?
      return "above-maximum" if type == "above_maximum"
      return type if %w(branch revision).include?(type)

      "unsupported" unless type == "version"
    end

    def self.from_check(result)
      analysis = result.analysis
      return new(result.updates) unless analysis

      new(analysis.findings.map { |finding| ManifestUpdater::Target.new(finding.package.normalized_url, finding.record) })
    end

    def initialize(records)
      @groups = {}
      @skipped = []
      records.each { |record| classify(ManifestUpdater::Target.wrap(record)) }
    end

    private

    def classify(target)
      record = target.record
      reason = self.class.skip_reason(record)
      return @skipped << record.merge("reason" => reason) if reason

      (@groups[record["source"]] ||= []) << target
    end
  end

  attr_reader :edits, :documents

  def initialize(result, workspace: Dir.pwd, overrides: [])
    @analysis = result.analysis
    @workspace = Pathname.new(workspace)
    @documents = @analysis&.documents || {}
    @overrides = overrides
    @edits = Edits.from_check(result)
  end

  def notes
    return [] if documents.empty?
    return ["Explicit lockfile overrides disable adjacent lockfile refreshes."] unless @overrides.empty?

    conflicts.map { |item| "The pooled pin for #{item.name} differs from the adjacent pin in #{item.source}. Lockfile refreshes disabled." }
  end

  def operations(applied)
    return [] unless documents.any? && notes.empty?
    return [] unless successful?(applied)

    candidates(applied&.applied || []).filter_map(&:operation).uniq.sort_by { |operation| operation.values_at("manifest", "package_identity") }
  end

  private

  def successful?(batch)
    @analysis.complete? && !batch&.failed?
  end

  def conflicts
    @analysis.checked.reject { |item| item.selection.adjacent? }
  end

  def candidates(applied)
    @analysis.findings.map { |finding| Candidate.new(finding, @workspace) }
      .select { |candidate| candidate.eligible?(applied) && candidate.consistent?(documents) }
  end
end
