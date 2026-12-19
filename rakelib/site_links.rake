# frozen_string_literal: true

# YARD copies Markdown links literally. Resolve guides to their generated pages
# and keep repository-only examples pinned to the source revision.
module SiteLinks
  LINK = %r{href="((?:\.\./)*(?:docs/|examples/)?[\w-]+\.md|LICENSE\.txt|gems/[\w-]+)(#[^"]+)?"}
  LAYERS = {
    "README.md" => "action",
    "gems/spm_version_updates" => "core",
    "gems/danger-spm_version_updates" => "danger"
  }.freeze
  REPOSITORY = "https://github.com/hbmartin/github-action-spm_version_updates/blob"

  def self.build(root, version)
    index = File.read("docs/pages/index.html").sub("{{VERSION}}", version)
    File.write("#{root}/index.html", index)
    rewrite(root)
  end

  def self.rewrite(root)
    revision = ENV.fetch("GITHUB_SHA") { `git rev-parse HEAD`.strip }
    Dir["#{root}/*/{index,file.*}.html"].each { |path| rewrite_page(path, revision) }
  end

  def self.rewrite_page(path, revision)
    html = File.read(path).gsub(LINK) {
      link, anchor = Regexp.last_match.captures
      destination = resolve(File.dirname(path), link, revision)
      %(href="#{destination}#{anchor}")
    }
    File.write(path, html)
  end

  def self.resolve(directory, link, revision)
    source = link.delete_prefix("../../").delete_prefix("../")
    return "#{REPOSITORY}/#{revision}/#{source}" if source.start_with?("examples/") || %w(MAINTENANCE.md LICENSE.txt).include?(source)

    layer = LAYERS[source]
    return "../#{layer}/index.html" if layer

    guide(directory, File.basename(source, ".md"))
  end

  def self.guide(directory, name)
    page = "file.#{name}.html"
    candidates = [page, "../action/#{page}", "../core/#{page}", "../danger/#{page}"]
    candidates.find { |candidate| File.file?(File.join(directory, candidate)) } || abort("Missing guide #{name} in #{directory}")
  end
end
