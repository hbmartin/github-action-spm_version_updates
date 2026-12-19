# frozen_string_literal: true

require "spm_version_updates/check_request"
require "spm_version_updates/pin_inventory"
require "spm_version_updates/spm_checker"
require_relative "../../support/shared_dependency"

RSpec.describe SpmVersionUpdates::PinInventory do
  it "preserves provenance and refuses conflicting explicit matches in scoped mode", :aggregate_failures do
    SharedDependency.with_shared_dependency do |paths|
      locks = paths.map { |path| ManifestParser.default_resolved_path(path) }
      pins = locks.flat_map { |lock| described_class.read(lock) }
      inventory = described_class.new(pins, policy: :scoped)
      key = "github.com/a/b"
      expect(locks.map { |lock| inventory.resolve(key, adjacent: lock).pin.value }).to eq(%w(1.0.0 1.2.0))
      expect(inventory.resolve(key).reason).to eq(:ambiguous_pin)
      expect(inventory.resolve(key, adjacent: "Other/Package.resolved").reason).to eq(:missing_pin)
      expect(described_class.new(pins.first(1), policy: :scoped).resolve(key).pin.path).to eq(locks.first)
    end
  end
end
