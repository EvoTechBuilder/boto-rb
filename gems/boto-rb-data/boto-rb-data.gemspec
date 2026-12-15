# frozen_string_literal: true

require_relative "lib/boto/database/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-data"
  spec.version = Boto::Database::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "Repositories, the :database plugin and migrations for Boto, on Boto::Orm."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + ["LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "boto-rb", "= #{Boto::Database::VERSION}"
  spec.add_dependency "bigdecimal", ">= 3.1"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.add_development_dependency "pg", "~> 1.5"
  spec.add_development_dependency "sqlite3", "~> 2.0"
end
