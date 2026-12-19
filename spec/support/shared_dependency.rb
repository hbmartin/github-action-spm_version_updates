# frozen_string_literal: true

require_relative "manifest_package_fixture"

# A pair of packages with one shared remote and two independent lockfiles.
module SharedDependency
  def self.with_shared_dependency
    Dir.mktmpdir do |root|
      yield [SharedDependency.shared_manifest(root, "App", "1.0.0"), SharedDependency.shared_manifest(root, "Tools", "1.2.0")]
    end
  end

  def self.shared_manifest(root, name, version)
    directory = File.join(root, name)
    Dir.mkdir(directory)
    ManifestPackageFixture.write_version(directory, version:)
  end

  def stub_shared_tags
    tags = %w(1.2.0 1.0.0).map { |value| SpmVersionUpdates::Semver.new(value) }
    allow(GitOperations).to receive(:version_tags).with(ManifestPackageFixture::DEFAULT_URL).and_return(tags)
  end
end
