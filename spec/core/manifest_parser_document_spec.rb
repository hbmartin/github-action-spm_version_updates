# frozen_string_literal: true

require "spm_version_updates/manifest_parser"

RSpec.describe ManifestParser do
  it "indexes active occurrences in the unmodified Unicode and CRLF input", :aggregate_failures do
    call = '.package(url: "https://github.com/a/b", /* 🥕 */ "1.0.0"..."2.0.0")'
    content = ["// #{call}", "/* /* nested */ #{call} */", call, call].join("\r\n")
    occurrences = described_class.document(content).declarations
    expect(occurrences.size).to eq(2)
    literal = occurrences.last.literal
    expect(literal.minimum.begin).to eq(content.rindex("1.0.0"))
    expect(content[literal.maximum]).to eq("2.0.0")
    expect(literal.operator).to eq("...")
  end
end
