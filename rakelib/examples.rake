# frozen_string_literal: true

# Regenerate only labeled workflow blocks, preserving surrounding prose.
module WorkflowExamples
  GUIDES = %w(README.md docs/cookbook.md).freeze
  BLOCK = %r{<!-- example:([a-z0-9-]+) -->.*?<!-- /example:\1 -->}m

  def self.render(path)
    File.read(path).gsub(BLOCK) { section(Regexp.last_match(1)) }
  end

  def self.section(name)
    source = File.read("examples/#{name}.yml")
    "<!-- example:#{name} -->\n```yaml\n#{source}```\n<!-- /example:#{name} -->"
  end

  def self.validate(path)
    expected = render(path)
    return if expected == File.read(path)

    abort("#{path} differs from examples/#{expected.scan(BLOCK).flatten.join(', ')}. Run bundle exec rake docs:examples")
  end
end

namespace(:docs) {
  desc "Regenerate canonical example excerpts"
  task(:examples) {
    WorkflowExamples::GUIDES.each { |guide| File.write(guide, WorkflowExamples.render(guide)) }
  }

  namespace(:examples) {
    desc "Check generated workflow excerpts and example links"
    task(:check) {
      WorkflowExamples::GUIDES.each { |guide| WorkflowExamples.validate(guide) }
      index = File.read("examples/README.md")
      index.scan(/\]\(([^)]+)\)/).flatten.each { |name| abort("Missing example #{name}") unless File.file?("examples/#{name}") }
      Dir["examples/*.yml"].each { |path| abort("Unlinked #{path}") unless index.include?("(#{File.basename(path)})") }
    }
  }
}
