# frozen_string_literal: true

require "tempfile"
require_relative "manifest_parser"
require_relative "semver"

# Plans literal changes using the exact declarations read by the checker.
module ManifestUpdater
  SUPPORTED_KINDS = %w(exactVersion upToNextMajorVersion upToNextMinorVersion versionRange).freeze

  # Public result of rewriting one manifest.
  Result = Struct.new(:content, :applied, :skipped, :changed, keyword_init: true) {
    def changed?
      changed
    end
  }

  # Keep the private declaration key separate from the record returned to reporters.
  Target = Data.define(:key, :record) {
    def self.wrap(update)
      return update if update.kind_of?(self)

      record = update.to_h.transform_keys(&:to_s)
      new(record["normalized_url"], record)
    end
  }

  # One replacement in the original, unmodified document.
  Edit = Data.define(:range, :replacement) {
    def offset
      range.begin
    end

    def apply(content)
      content[range] = replacement
    end

    def self.upper_bound(literal, version)
      target = literal.operator == "..." ? version.to_s : "#{version.major + 1}.0.0"
      new(literal.maximum, target)
    end
  }

  # All occurrences of a single dependency must agree before any is edited.
  Change = Data.define(:record, :matches) {
    def kind
      record["requirement_kind"]
    end

    def reason
      return "declaration_not_found" if matches.empty?
      return "unsupported_requirement_kind" unless SUPPORTED_KINDS.include?(kind)
      return "unsupported_syntax" if matches.any?(&:reason)

      return "requirement_mismatch" unless compatible?

      "would_downgrade" if downgrade?
    end

    def downgrade?
      requirement = matches.first.literal.requirement
      minimum = requirement.fetch(kind == "exactVersion" ? "version" : "minimumVersion")
      version < SpmVersionUpdates::Semver.new(minimum)
    end

    def version
      SpmVersionUpdates::Semver.new(record.fetch("available_version"))
    end

    def compatible?
      requirements = matches.map { |item| item.literal.requirement }
        .uniq
      requirements.one? && requirements.first["kind"] == kind
    end

    def edits
      matches.map { |item| edit(item.literal) }
    end

    def edit(literal)
      expand? ? Edit.upper_bound(literal, version) : Edit.new(literal.minimum, version.to_s)
    end

    def expand?
      record["type"] == "above_maximum" && kind == "versionRange"
    end

    def verified?(document)
      key = matches.first.key
      occurrences = document.declarations.select { |item| item.key == key }
      updated = with(matches: occurrences)
      occurrences.size == matches.size && updated.matches_target?(document.content)
    end

    def matches_target?(content)
      !reason && edits.all? { |edit| content[edit.range] == edit.replacement }
    end
  }

  # In-memory plan for a single manifest. No file access during planning.
  class Plan
    attr_reader :document, :changes, :skipped

    def initialize(document, updates)
      @document = document
      @changes = []
      @skipped = []
      collect(updates)
    end

    def collect(updates)
      updates.map { |update| Target.wrap(update) }
        .uniq.each { |target| plan(target) }
    end

    def result
      content = rewritten
      verify(content) unless changes.empty?
      Result.new(content:, applied: changes.map(&:record), skipped:, changed: content != document.content)
    end

    private

    def plan(target)
      matches = document.declarations.select { |item| item.key == target.key }
      change = Change.new(target.record, matches)
      issue = change.reason || ("already_current" if change.matches_target?(document.content))
      classify(change, issue)
    end

    def classify(change, issue)
      record = change.record
      issue ? skipped << record.merge("reason" => issue) : changes << change
    end

    def rewritten
      content = document.content.dup
      sorted_edits.reverse_each { |edit| edit.apply(content) }
      content
    end

    def sorted_edits
      edits = changes.flat_map(&:edits).sort_by(&:offset)
      raise(ArgumentError, "Overlapping manifest updates") if edits.each_cons(2).any? { |left, right| left.range.end > right.range.begin }

      edits
    end

    def verify(content)
      updated = ManifestParser.document(content)
      return if changes.all? { |change| change.verified?(updated) }

      raise(ArgumentError, "Rewritten manifest failed verification")
    end
  end

  def self.rewrite(content, updates)
    Plan.new(ManifestParser.document(content), updates).result
  end

  def self.update_file(manifest_path, updates, document: ManifestParser.read(manifest_path))
    execute(manifest_path, Plan.new(document, updates))
  end

  def self.execute(path, plan)
    result = plan.result
    return result unless result.changed?

    write(path, result.content) { verify_original(path, plan.document) }
    result
  end

  def self.verify_original(path, document)
    raise(IOError, "Cannot update a symlinked manifest: #{path}") if File.symlink?(path)
    raise(IOError, "Manifest changed since analysis: #{path}") if File.read(path) != document.content
  end

  def self.prepare(file, path, content)
    file.write(content)
    file.chmod(File.stat(path).mode & 0o777)
    file.close
  end

  def self.write(path, content)
    Tempfile.create(".spm-update", File.dirname(path)) { |file|
      prepare(file, path, content)
      yield
      File.rename(file.path, path)
    }
  end
end
