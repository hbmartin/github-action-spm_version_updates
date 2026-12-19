# frozen_string_literal: true

require "spm_version_updates/spm_checker"
require_relative "../../support/shared_dependency"

RSpec.describe SpmVersionUpdates::Analysis do
  include SharedDependency

  def analyze(paths, overrides: [], checker: SpmChecker.new)
    request = SpmVersionUpdates::CheckRequest.build(checker, :manifest, sources: paths, overrides:)
    described_class.new(request, policy: :scoped).call
  end

  [false, true].each do |reverse|
    it "only finds the App update with reverse order set to #{reverse}", :aggregate_failures do
      stub_shared_tags
      SharedDependency.with_shared_dependency do |paths|
        result = analyze(reverse ? paths.reverse : paths)
        expect(result).to be_complete
        expect(result.findings.map(&:severity)).to eq(["minor"])
        expect(result.records.first).to include("source" => paths.first, "current_version" => "1.0.0")
        expect(GitOperations).to have_received(:version_tags).once
      end
    end
  end

  it "never borrows a missing adjacent pin", :aggregate_failures do
    stub_shared_tags
    checker = SpmChecker.new
    checker.missing_resolved_handler = ->(_paths) {}
    SharedDependency.with_shared_dependency do |paths|
      File.unlink(ManifestParser.default_resolved_path(paths.first))
      result = analyze(paths, checker:)
      expect(result.diagnostics.map(&:reason)).to eq(%i(missing_resolved missing_pin))
      expect(result.checked.map(&:source)).to eq([paths.last])
    end
  end

  it "keeps explicit conflicts visible for both affected manifests", :aggregate_failures do
    SharedDependency.with_shared_dependency do |paths|
      locks = paths.map { |path| ManifestParser.default_resolved_path(path) }
      result = analyze(paths, overrides: locks)
      expect(result.checked).to be_empty
      expect(result.diagnostics.map(&:reason)).to eq(%i(ambiguous_pin ambiguous_pin))
      expect(result.diagnostics.first.message).to include(*locks)
    end
  end

  it "shares branch requests while keeping each result", :aggregate_failures do
    allow(GitOperations).to receive(:branch_last_commit).and_return("def456")
    SharedDependency.with_shared_dependency do |paths|
      paths.each { |path| ManifestPackageFixture.write_branch(File.dirname(path)) }
      expect(analyze(paths).records.map { |record| record["source"] }).to eq(paths)
      expect(GitOperations).to have_received(:branch_last_commit).once
    end
  end

  it "associates one handled remote failure with both sources", :aggregate_failures do
    checker = SpmChecker.new
    errors = []
    checker.lookup_failure_handler = ->(_package, error) { errors << error }
    allow(GitOperations).to receive(:version_tags).and_raise(GitOperations::LsRemoteError, "unavailable")
    SharedDependency.with_shared_dependency do |paths|
      result = analyze(paths, checker:)
      expect(errors.size).to eq(1)
      expect(result.diagnostics.map(&:source)).to eq(paths)
      expect(result).not_to be_complete
    end
  end
end
