# frozen_string_literal: true

require_relative "lib/boto/telemetry/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-telemetry"
  spec.version = Boto::Telemetry::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "Monitor agent (requests, errors, traces and runtime) and request logs for Boto"
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + ["LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "boto-rb", "= #{Boto::Telemetry::VERSION}"
end
