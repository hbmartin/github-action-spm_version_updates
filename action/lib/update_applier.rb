# frozen_string_literal: true

require "spm_version_updates/credential_redactor"
require_relative "update_plan"

# Execute a plan one file at a time, retaining successes when another file fails.
class UpdateApplier
  # Summary of manifest rewrites attempted by apply-updates mode.
  Result = Struct.new(:applied, :skipped, :failed, keyword_init: true) {
    def applied_count
      applied.size
    end

    def failed?
      failed.any?
    end

    def to_json_records
      applied
    end
  }

  def self.from_plan(plan)
    new(plan.edits, documents: plan.documents)
  end

  def initialize(records, updater: ManifestUpdater, documents: {})
    @edits = records.kind_of?(UpdatePlan::Edits) ? records : UpdatePlan::Edits.new(records)
    @documents = documents
    @updater = updater
    @result = Result.new(applied: [], skipped: @edits.skipped.dup, failed: [])
  end

  def apply
    @edits.groups.each { |source, records| apply_source(source, records) }
    @result
  end

  private

  def apply_source(source, records)
    result = update(source, records)
    @result.applied.concat(result.applied)
    @result.skipped.concat(result.skipped)
  rescue StandardError => error
    @result.failed << { source:, error: CredentialRedactor.redact(error.message) }
  end

  def update(source, records)
    return @updater.update_file(source, records.map(&:record)) if @documents.empty?

    @updater.update_file(source, records, document: @documents.fetch(source))
  end
end
