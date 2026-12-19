# frozen_string_literal: true

# Regenerate only labeled workflow blocks, preserving surrounding prose.
module WorkflowExcerpts
  EXCERPTS = {
    "README.md" => %w(xcode basic),
    "docs/cookbook.md" => %w(tracking pull-request bump bump-v3)
  }.freeze
  GUIDES = EXCERPTS.keys.freeze
  BLOCK = %r{<!-- example:([a-z0-9-]+) -->.*?<!-- /example:\1 -->}m

  def self.render(path)
    source = File.read(path)
    validate_markers(path, source)
    source.gsub(BLOCK) { section(Regexp.last_match(1)) }
  end

  def self.validate_markers(path, source)
    names = EXCERPTS.fetch(path)
    expected = names.flat_map { |name| ["<!-- example:#{name} -->", "<!-- /example:#{name} -->"] }
    return if source.scan(%r{<!-- /?example:[^>]+ -->}) == expected

    raise(ArgumentError, "Restore paired example markers in #{path} for #{names.join(', ')}. Then run bundle exec rake docs:examples")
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
    WorkflowExcerpts::GUIDES.each { |guide| File.write(guide, WorkflowExcerpts.render(guide)) }
  }

  namespace(:examples) {
    desc "Check generated workflow excerpts and example links"
    task(:check) {
      WorkflowExcerpts::GUIDES.each { |guide| WorkflowExcerpts.validate(guide) }
      index = File.read("examples/README.md")
      index.scan(/\]\(([^)]+)\)/).flatten.each { |name| abort("Missing example #{name}") unless File.file?("examples/#{name}") }
      Dir["examples/*.yml"].each { |path| abort("Unlinked #{path}") unless index.include?("(#{File.basename(path)})") }
    }
  }
}
