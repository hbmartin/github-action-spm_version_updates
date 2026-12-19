# frozen_string_literal: true

require_relative "check_request"
require_relative "evaluator"
require_relative "remote_snapshot"
require_relative "source_reader"

module SpmVersionUpdates
  # All facts from one invocation. Raised errors remain part of the public API.
  CheckResult = Data.define(:findings, :diagnostics, :warnings, :documents, :checked, :skipped) {
    def complete?
      diagnostics.empty? && warnings.empty?
    end

    def records
      findings.map(&:record)
    end
  }

  # Coordinates one run. Strict errors propagate, handled gaps stay in the result.
  # @api private
  class Analysis
    def initialize(request, policy: :pooled)
      @request = request
      @reader = SourceReader.new(request, policy)
      @skipped = []
      @checked = []
      @reported = {}
    end

    def call(sources = @reader.read)
      eligible = dependencies(sources)
      values, failures = RemoteSnapshot.new(options).fetch(eligible)
      findings = eligible.flat_map { |item| evaluate(item, values, failures) }
      result(findings)
    end

    private

    def options
      @request.options
    end

    def result(findings)
      CheckResult.new(findings.freeze, @reader.diagnostics.freeze, @reader.warnings.freeze, @reader.documents.freeze, @checked.freeze, @skipped.freeze)
    end

    def dependencies(sources)
      sources.flat_map(&:dependencies).filter_map { |item| eligible(item) }
    end

    def eligible(item)
      return skip(item) if item.excluded?(@request)
      return skip(item, *item.missing_issue) unless item.resolved_version

      item.validate_host!(options[:allow_hosts])
      item
    end

    def skip(item, reason = nil, message = nil)
      @skipped << item
      @reader.diagnostics << Diagnostic.new(reason, item.source, message) if reason
      nil
    end

    def evaluate(item, values, failures)
      key = item.request_key
      error = failures[key]
      return failed_lookup(item, error) if error

      compare(item, values.fetch(key, []))
    end

    def compare(item, remote)
      findings = Evaluator.new(item, options).evaluate(remote)
      @checked << item
      findings
    rescue ArgumentError => error
      recovery(item, :invalid_requirement, error)
    end

    def failed_lookup(item, error)
      @reported[item.request_key] ||= notify(item, error)
      recovery(item, :lookup_failure, error)
    end

    def recovery(item, reason, error)
      skip(item, reason, error.message)
      []
    end

    def notify(package, exception)
      handler = options[:lookup_failure_handler]
      raise(exception) unless handler

      handler.call(package, exception)
      exception
    end
  end
end
