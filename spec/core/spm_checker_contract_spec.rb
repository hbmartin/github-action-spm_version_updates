# frozen_string_literal: true

require "spm_version_updates/check_request"
require "spm_version_updates/pin_inventory"
require "spm_version_updates/spm_checker"
require_relative "../support/shared_dependency"

RSpec.describe SpmChecker do
  include SharedDependency

  it "records both orders of the v3 pooled lookup", :aggregate_failures do
    stub_shared_tags
    SharedDependency.with_shared_dependency do |paths|
      checker = described_class.new
      expect(checker.check_manifests(paths).updates).to be_empty
      records = checker.check_manifests(paths.reverse).updates
      expect(records.map { |record| record.fetch("source") }).to eq(paths.reverse)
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
