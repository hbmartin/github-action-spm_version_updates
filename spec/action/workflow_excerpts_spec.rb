# frozen_string_literal: true

require "rake"

load File.expand_path("../../rakelib/examples.rake", __dir__)

RSpec.describe WorkflowExcerpts do
  let(:path) { "README.md" }
  let(:source) { File.read(File.expand_path("../../README.md", __dir__)) }

  it "rejects incomplete, missing, renamed and duplicate marker pairs", :aggregate_failures do
    marker = "<!-- example:basic -->"
    [
      source.sub(marker, ""),
      source.sub("<!-- /example:basic -->", ""),
      source.gsub("example:basic", "example:other"),
      source.gsub(%r{<!-- /?example:basic -->}, ""),
      source + marker,
    ].each do |edited|
      expect { described_class.validate_markers(path, edited) }
        .to raise_error(ArgumentError, /README.md.*basic/)
    end
  end
end
