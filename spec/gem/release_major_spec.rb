# frozen_string_literal: true

require "open3"

RSpec.describe "Release major check" do # rubocop:disable RSpec/DescribeClass
  let(:script) { File.expand_path("../../.github/scripts/check_release_major.sh", __dir__) }

  %w(2.0.1 2.9.9).each do |version|
    it "rejects #{version} on the v3 release line", :aggregate_failures do
      _stdout, stderr, status = Open3.capture3("bash", script, version)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Cut v2 releases from v2-compatible code.")
    end
  end

  %w(3.0.0 3.0.0.pre 4.0.0).each do |version|
    it "accepts #{version} on the v3 release line" do
      _stdout, _stderr, status = Open3.capture3("bash", script, version)

      expect(status).to be_success
    end
  end
end
