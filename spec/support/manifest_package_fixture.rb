# frozen_string_literal: true

require "json"
require "tmpdir"

# Writes temporary Swift package manifests and resolved files for specs.
class ManifestPackageFixture
  DEFAULT_URL = "https://github.com/a/b"
  BRANCH_URL = "git@metadata.internal:a/b.git"
  REVISION_URL = "https://metadata.internal/a/b"

  class << self
    def write(dir, options)
      manifest = File.join(dir, "Package.swift")
      url = options.fetch(:url)
      File.write(manifest, ".package(url: \"#{url}\", #{options.fetch(:requirement)})")
      File.write(
        File.join(dir, "Package.resolved"),
        {
          "pins" => [{ "location" => url, "state" => options.fetch(:resolved_state) }],
          "version" => 2
        }.to_json
      )
      manifest
    end

    def write_version(dir, options = {})
      write(
        dir,
        url: options.fetch(:url, DEFAULT_URL),
        requirement: options.fetch(:requirement, 'from: "1.0.0"'),
        resolved_state: { "version" => options.fetch(:version, "1.0.0") }
      )
    end

    def write_branch(dir)
      write(dir, url: BRANCH_URL, requirement: 'branch: "main"', resolved_state: { "revision" => "abc123" })
    end

    def write_revision(dir)
      write(dir, url: REVISION_URL, requirement: 'revision: "abc123"', resolved_state: { "revision" => "abc123" })
    end
  end
end
