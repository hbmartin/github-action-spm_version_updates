# frozen_string_literal: true

require "spm_version_updates/check_request"
require "spm_version_updates/pin_inventory"
require "spm_version_updates/spm_checker"
require_relative "../support/shared_dependency"

RSpec.describe SpmChecker do
  include SharedDependency

  it "reports only the outdated manifest in either order", :aggregate_failures do
    stub_shared_tags
    SharedDependency.with_shared_dependency do |paths|
      checker = described_class.new
      forward = checker.check_manifests(paths).updates
      records = checker.check_manifests(paths.reverse).updates
      expect(records).to eq(forward)
      expect(records.map { |record| record.fetch("source") }).to eq([paths.first])
      expect(records.first.except("source")).to eq(
        "type" => "version",
        "package" => "a/b",
        "normalized_url" => "github.com/a/b",
        "repository_url" => "https://github.com/a/b",
        "current_version" => "1.0.0",
        "available_version" => "1.2.0",
        "requirement_kind" => "upToNextMajorVersion",
        "package_identity" => "b",
        "note" => "up to next major",
        "message" => "Newer version of a/b: 1.2.0",
        "suggested_command" => "swift package update b"
      )
      expect(GitOperations).to have_received(:version_tags).twice
    end
  end

  it "uses an explicit shared lock or identical pins without positional matching", :aggregate_failures do
    stub_shared_tags
    SharedDependency.with_shared_dependency do |paths|
      checker = described_class.new
      locks = paths.map { |path| ManifestParser.default_resolved_path(path) }
      expected = checker.check_manifests(paths, [locks.first]).updates
      File.write(locks.last, File.read(locks.first))
      expect(expected.size).to eq(2)
      expect(checker.check_manifests(paths, locks.reverse).updates).to eq(expected)
    end
  end

  it "reports conflicts in either Xcode workspace without lookup", :aggregate_failures do
    SharedDependency.with_shared_dependency do |paths|
      locks = paths.map { |path| ManifestParser.default_resolved_path(path) }
      allow(XcodeParser).to receive_messages(get_packages: ManifestParser.get_packages(paths.first), resolved_paths: locks.reverse)
      allow(GitOperations).to receive(:version_tags)
      analysis = described_class.new.check_for_updates("App.xcodeproj").analysis
      expect(analysis).not_to be_complete
      expect(analysis.diagnostics.first.message).to include(*locks)
      expect(GitOperations).not_to have_received(:version_tags)
    end
  end

  it "snapshots options without normalizing the caller's arrays in place", :aggregate_failures do
    checker = described_class.new
    checker.allow_hosts = ["GitHub.com"]
    request = SpmVersionUpdates::CheckRequest.build(checker, :manifest, sources: ["Package.swift"])
    checker.check_branches = false
    expect(request.options[:allow_hosts]).to eq(["github.com"])
    expect(checker.allow_hosts).to eq(["GitHub.com"])
    expect(request).to be_enabled("branch")
    expect(request).not_to be_enabled("exactVersion")
  end
end
