# frozen_string_literal: true

require "tmpdir"

load File.expand_path("../../rakelib/site_links.rake", __dir__)

RSpec.describe SiteLinks do
  it "resolves guide and local sections to YARD IDs and preserves repository fragments", :aggregate_failures do
    Dir.mktmpdir do |root|
      Dir.mkdir("#{root}/action")
      Dir.mkdir("#{root}/core")
      File.write("#{root}/action/file.cookbook.html", '<h2 id="Checking_pull_requests_from_forks">Forks</h2>')
      path = "#{root}/core/file.upgrading-to-v4.html"
      File.write(path, <<~HTML)
        <h2 id="Why_this_action_">Why this action?</h2>
        <a href="#why-this-action">Why</a>
        <a href="cookbook.md#checking-pull-requests-from-forks">Forks</a>
        <a href="../../MAINTENANCE.md#release-process">Release</a>
        <a href="https://example.org/docs.md#external">External</a>
      HTML
      described_class.rewrite_page(path, "abc")
      html = File.read(path)
      expect(html).to include('href="#Why_this_action_"', 'href="../action/file.cookbook.html#Checking_pull_requests_from_forks"')
      expect(html).to include("blob/abc/MAINTENANCE.md#release-process", "https://example.org/docs.md#external")
      described_class.rewrite_page(path, "abc")
      expect(File.read(path)).to eq(html)
    end
  end

  it "rejects a section missing from an existing page" do
    Dir.mktmpdir do |dir|
      path = "#{dir}/index.html"
      File.write(path, '<a href="cookbook.md#missing">Missing</a>')
      File.write("#{dir}/file.cookbook.html", '<h2 id="Other">Other</h2>')
      expect { described_class.rewrite_page(path, "abc") }
        .to raise_error(ArgumentError, /file.cookbook.html#missing/)
    end
  end
end
