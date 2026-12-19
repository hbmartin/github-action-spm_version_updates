# frozen_string_literal: true

require "yaml"

# Read the checked-in release workflows alongside the disposable Git rehearsal.
module ReleaseWorkflows
  def self.read(name)
    YAML.load_file(File.expand_path("../../.github/workflows/#{name}.yml", __dir__))
  end
end

RSpec.describe ReleaseWorkflows do
  %w(lint_and_test e2e).each do |name|
    it "runs #{name} push checks on both release lines" do
      expect(described_class.read(name).dig(true, "push", "branches")).to contain_exactly("main", "maintenance/v3")
    end
  end

  it "keeps the promotion tool separate from historical checkouts", :aggregate_failures do
    tools, target, promote = described_class.read("move_major_tag").dig("jobs", "move-tag", "steps")
    expect(tools.fetch("with")).to include("ref" => "${{ github.event.repository.default_branch }}", "path" => "tooling")
    expect(target.fetch("with")).to include("path" => "target", "ref" => a_string_starting_with("refs/tags/"))
    expect(promote.fetch("working-directory")).to eq("target")
    expect(promote.fetch("run")).to include("../tooling/.github/scripts/release.py promote")
  end

  it "limits automatic Pages builds to the latest release" do
    build = described_class.read("docs").dig("jobs", "build")
    expect(build.fetch("if")).to eq("github.event_name == 'workflow_dispatch' || github.event.release.tag_name == needs.latest.outputs.tag")
  end
end
