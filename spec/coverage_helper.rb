# frozen_string_literal: true

require "simplecov"
require "simplecov-cobertura"

SimpleCov.start do
  formats :html, SimpleCov::Formatter::CoberturaFormatter
  cover "{action,gems/*}/lib/**/*.rb"
  skip "/spec/"

  coverage :line, minimum: ENV.fetch("SIMPLECOV_MINIMUM_COVERAGE").to_f if ENV["SIMPLECOV_MINIMUM_COVERAGE"]
end
