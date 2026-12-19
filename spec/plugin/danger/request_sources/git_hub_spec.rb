# frozen_string_literal: true

require "danger"
require "tmpdir"

RSpec.describe Danger::RequestSources::GitHub do
  it "prepares the PR branches offline when the trusted checkout contains both commits", :aggregate_failures do
    Dir.mktmpdir do |dir|
      git = Danger::GitRepo.new
      git.folder = dir
      git.exec("init -q -b main")
      git.exec("-c user.name=Fixture -c user.email=test@example.org commit --allow-empty -qm base")
      base = git.head_commit
      git.exec("checkout -qb feature")
      git.exec("-c user.name=Fixture -c user.email=test@example.org commit --allow-empty -qm feature")
      head = git.head_commit
      git.exec("checkout -q --detach #{base}")
      github = described_class.new(nil, {})
      github.scm = git
      github.pr_json = {
        "base" => { "ref" => "main", "sha" => base },
        "head" => { "ref" => "feature", "sha" => head }
      }
      github.setup_danger_branches
      expect(git.exec("rev-parse danger_base")).to eq(base)
      expect(git.exec("rev-parse danger_head")).to eq(head)
      expect(git.head_commit).to eq(base)
    end
  end
end
