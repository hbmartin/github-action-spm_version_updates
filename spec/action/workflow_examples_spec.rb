# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require "yaml"
require_relative "../../action/lib/action"

# Run each consumer check with its own inputs and the local implementation.
module WorkflowExamples
  ROOT = File.expand_path("../..", __dir__)
  INPUTS = YAML.load_file(File.join(ROOT, "action.yml")).fetch("inputs").keys.freeze
  PROJECTS = { "Modules" => "e2e/manifest", "BuildTools" => "e2e/manifest", "MyApp.xcodeproj" => "e2e/E2EFixture.xcodeproj" }.freeze

  def self.jobs(name)
    YAML.load_file(File.join(ROOT, "examples", "#{name}.yml")).fetch("jobs").values
  end

  def self.checks
    Dir[File.join(ROOT, "examples/*.yml")].flat_map { |path| steps(path) }
  end

  def self.steps(path)
    jobs(File.basename(path, ".yml")).flat_map { |job| job.fetch("steps") }
      .select { |step| step["uses"].to_s.start_with?("hbmartin/github-action-spm_version_updates@") }
  end

  def self.copy_projects(dir)
    PROJECTS.each { |target, source| FileUtils.cp_r(File.join(ROOT, source), File.join(dir, target)) }
  end

  def self.inputs_for(inputs)
    inputs.to_h { |name, value| ["INPUT_#{name.tr('-', '_').upcase}", value.to_s] }
  end

  def self.workspace(&block)
    Dir.mktmpdir do |dir|
      copy_projects(dir)
      Dir.chdir(dir, &block)
    end
  end
end

RSpec.describe WorkflowExamples do
  let(:sink) { instance_double(ReporterSink, configure: nil, tracking_issue_run?: false, tracking_issue_result: nil, publish_updates: nil, clear: nil) }

  let(:clean_env) {
    ENV.reject { |key, _| key.start_with?("INPUT_", "GITHUB_") }
      .merge("GITHUB_OUTPUT" => "results")
  }

  def run_example(inputs)
    original = ENV.to_h
    ENV.replace(clean_env.merge(described_class.inputs_for(inputs)))
    Action.new(reporter_sink: sink).run
  ensure
    ENV.replace(original)
  end

  described_class.checks.each_with_index do |step, index|
    it "runs local check #{index + 1} without changing consumer inputs", :aggregate_failures do
      local = step.merge("uses" => "./")
      inputs = local.fetch("with")
      expect(inputs).to eq(step.fetch("with"))
      expect(inputs.keys - described_class::INPUTS).to be_empty
      allow(GitOperations).to receive(:version_tags).and_return([SpmVersionUpdates::Semver.new("1.2.3")])
      described_class.workspace do
        run_example(inputs)
        expect(File.read("results")).to match(/updates-found=[12]/)
      end
    end
  end

  it "selects a single PR check for either origin and limits forks", :aggregate_failures do
    internal, fork = described_class.jobs("pull-request")
    expect(internal["if"]).to eq("github.event.pull_request.head.repo.full_name == github.repository")
    expect(fork["if"]).to eq(internal["if"].sub("==", "!="))
    expect(fork["steps"].first["with"]).to include("persist-credentials" => false)
    expect(fork["steps"].last["with"]).to include("comment" => false, "allow-hosts" => "github.com", "cache-version-tags" => false)
    expect(described_class.jobs("danger").first["if"]).to eq(internal["if"])
  end

  it "fetches both Danger commits in the trusted checkout without persisting credentials" do
    checkout = described_class.jobs("danger").first.fetch("steps").first
    expect(checkout.fetch("with")).to include(
      "ref" => "${{ github.event.pull_request.base.sha }}",
      "path" => "trusted",
      "fetch-depth" => 0,
      "persist-credentials" => false
    )
  end

  it "limits the mutation job to scheduled or manual default-branch runs and a verified diff", :aggregate_failures do
    bump = described_class.jobs("bump").first
    expect(bump["if"]).to include("github.event_name == 'schedule'", "github.event_name == 'workflow_dispatch'", "github.event.repository.default_branch")
    expect(bump["steps"].last["if"]).to eq("steps.resolve.outputs.ready == 'true'")
    expect(bump["steps"].last.dig("with", "branch")).to eq("spm-version-bumps")
  end
end
