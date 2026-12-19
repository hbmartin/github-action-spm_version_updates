# frozen_string_literal: true

require "spm_version_updates"
require_relative "../../action/lib/update_applier"
require_relative "../support/shared_dependency"

RSpec.describe UpdatePlan do
  include SharedDependency

  let(:checker) {
    SpmChecker.new.tap { |instance| instance.check_when_exact = instance.check_revisions = instance.report_above_maximum = true }
  }

  def plan_for(paths, overrides: [])
    result = checker.check_manifests(paths, overrides)
    described_class.new(result, workspace: File.dirname(Array(paths).first), overrides:)
  end

  def operation
    { "manifest" => "Package.swift", "lockfile" => "Package.resolved", "package_identity" => "b" }
  end

  ['from: "2.0.0"', 'exact: "2.0.0"', '.upToNextMinor(from: "2.0.0")', '"2.0.0"..<"3.0.0"'].each do |requirement|
    it "blocks edits and refreshes for a stale pin under #{requirement}", :aggregate_failures do
      stub_shared_tags
      Dir.mktmpdir do |root|
        path = ManifestPackageFixture.write_version(root, requirement:)
        original = File.read(path)
        plan = plan_for(path)
        expect(plan.operations(nil)).to be_empty
        result = UpdateApplier.from_plan(plan).apply
        expect(result.applied).to be_empty
        expect(plan.operations(result)).to be_empty
        expect(File.read(path)).to eq(original)
      end
    end
  end

  %w(https://github.com/a/b.git ssh://git@github.com/a/b.git).each do |url|
    it "matches exact edits by private declaration key for #{url}", :aggregate_failures do
      allow(GitOperations).to receive(:version_tags).with(url).and_return([SpmVersionUpdates::Semver.new("1.2.0")])
      Dir.mktmpdir do |root|
        path = ManifestPackageFixture.write_version(root, url:, requirement: 'exact: "1.0.0"')
        plan = plan_for(path)
        result = UpdateApplier.from_plan(plan).apply
        expect(result.applied_count).to eq(1)
        expect(result.applied.to_json).not_to include("git@")
        expect(result.skipped).to be_empty
        expect(File.read(path)).to eq(%(.package(url: "#{url}", exact: "1.2.0")))
        expect(plan.operations(result)).to eq([operation])
      end
    end
  end

  it "refreshes a range once even alongside an above-maximum finding", :aggregate_failures do
    tags = %w(2.0.0 1.2.0).map { |version| SpmVersionUpdates::Semver.new(version) }
    allow(GitOperations).to receive(:version_tags).and_return(tags)
    Dir.mktmpdir do |root|
      path = ManifestPackageFixture.write_version(root)
      plan = plan_for(path)
      expect(plan.operations(nil)).to eq([operation])
      expect(plan.operations(UpdateApplier.from_plan(plan).apply)).to eq([operation])
      expect(File.read(path)).to include("1.2.0")
    end
  end

  it "requires a successful exact edit and reports no change when repeated", :aggregate_failures do
    stub_shared_tags
    Dir.mktmpdir do |root|
      path = ManifestPackageFixture.write_version(root, requirement: 'exact: "1.0.0"')
      plan = plan_for(path)
      expect(plan.operations(nil)).to be_empty
      expect(plan.operations(UpdateApplier.from_plan(plan).apply)).to eq([operation])
      retry_plan = plan_for(path)
      expect(retry_plan.operations(UpdateApplier.from_plan(retry_plan).apply)).to be_empty
    end
  end

  it "refuses a stale manifest and still attempts the next one", :aggregate_failures do
    stub_shared_tags
    SharedDependency.with_shared_dependency do |paths|
      ManifestPackageFixture.write_version(File.dirname(paths.last))
      plan = plan_for(paths)
      File.write(paths.first, "changed")
      result = UpdateApplier.from_plan(plan).apply
      expect(result.failed.first[:error]).to include(paths.first)
      expect(result.applied_count).to eq(1)
      expect(plan.operations(result)).to be_empty
      expect(File.read(paths.first)).to eq("changed")
    end
  end

  it "allows a branch refresh without a rewrite and excludes revision notices", :aggregate_failures do
    allow(GitOperations).to receive_messages(branch_last_commit: "def456", version_tags: [SpmVersionUpdates::Semver.new("1.1.0")])
    Dir.mktmpdir do |root|
      plan = plan_for(ManifestPackageFixture.write_branch(root))
      expect(plan.operations(nil)).to eq([operation])
      expect(UpdateApplier.from_plan(plan).apply.applied).to be_empty
      expect(plan_for(ManifestPackageFixture.write_revision(root)).operations(nil)).to be_empty
    end
  end

  it "does not authorize an override or a partially parsed manifest", :aggregate_failures do
    stub_shared_tags
    Dir.mktmpdir do |root|
      path = ManifestPackageFixture.write_version(root)
      plan = plan_for(path, overrides: [ManifestParser.default_resolved_path(path)])
      expect(plan.operations(nil)).to be_empty
      expect(plan.notes.join).to include("overrides")
      File.open(path, "a") { |file| file.puts(".package(") }
      expect(plan_for(path).operations(nil)).to be_empty
    end
  end

  it "plans only the outdated manifest in either order", :aggregate_failures do
    stub_shared_tags
    SharedDependency.with_shared_dependency do |paths|
      workspace = File.dirname(paths.first, 2)
      [paths, paths.reverse].each do |order|
        plan = described_class.new(checker.check_manifests(order), workspace:)
        expect(plan.operations(nil)).to eq([operation.merge("manifest" => "App/Package.swift", "lockfile" => "App/Package.resolved")])
      end
    end
  end
end
