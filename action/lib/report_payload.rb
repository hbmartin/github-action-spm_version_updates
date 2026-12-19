# frozen_string_literal: true

require "spm_version_updates/credential_redactor"
require "spm_version_updates/update_severity"

# Shared reporting data and threshold counts, independent of the output sinks.
class ReportPayload
  attr_reader :updates, :parse_warnings, :missing_resolved

  def self.from_check(result, plan, **attributes)
    applied_updates = attributes[:applied_updates]
    missing, diagnostics = Array(result.analysis&.diagnostics).partition { |gap| gap.reason == :missing_resolved }
    new(
      updates: result.updates,
      parse_warnings: result.parse_warnings,
      missing_resolved: missing.map(&:record),
      diagnostics: diagnostics.map(&:record),
      operations: plan.operations(applied_updates),
      notes: plan.notes,
      **attributes
    )
  end

  def self.normalize(values)
    Array(values).map { |record| sanitize(record.to_h.transform_keys(&:to_s).compact) }
  end

  def self.sanitize(record)
    record.transform_values { |value| value.kind_of?(String) ? CredentialRedactor.redact(value) : value }
  end

  def initialize(updates:, parse_warnings: [], missing_resolved: [], **attributes)
    @updates, @parse_warnings, @missing_resolved = [updates, parse_warnings, missing_resolved].map { |values| self.class.normalize(values) }
    @attributes = attributes
  end

  def complete?
    parse_warnings.empty? && missing_resolved.empty? && diagnostics.empty? && !applied_updates&.failed?
  end

  def records
    @records ||= updates.map { |record| UpdateSeverity.apply(record) }
  end

  def severity_counts
    @severity_counts ||= UpdateSeverity.counts(records)
  end

  def notices
    messages = diagnostics.map { |gap| [gap["source"], gap["message"]].compact.join(" — ") }
    messages.unshift("Dependency check incomplete.") unless complete?
    messages + notes
  end

  def diagnostics
    self.class.normalize(@attributes[:diagnostics])
  end

  def timings
    @attributes[:timings]
  end

  def applied_updates
    @attributes[:applied_updates]
  end

  def operations
    @attributes.fetch(:operations, [])
  end

  def notes
    @attributes.fetch(:notes, [])
  end
end
