# frozen_string_literal: true

require_relative "lib/boto/jobs/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-jobs"
  spec.version = Boto::Jobs::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "Background jobs for Boto: a queue in the project's database, schedules and restartable batches."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + Dir["db/**/*.rb"] + ["LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "async", "~> 2.46"
  spec.add_dependency "boto-rb", "= #{Boto::Jobs::VERSION}"
  spec.add_dependency "boto-rb-data", "= #{Boto::Jobs::VERSION}"
  spec.add_dependency "csv", "~> 3.3"
  spec.add_dependency "zeitwerk", "~> 2.7"
end
