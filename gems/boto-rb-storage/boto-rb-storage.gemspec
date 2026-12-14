# frozen_string_literal: true

require_relative "lib/boto/storage/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-storage"
  spec.version = Boto::Storage::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "File storage for Boto: named services from config/storage.yml, disk and memory services, signed URLs served by the app."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + ["LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "boto-rb", "= #{Boto::Storage::VERSION}"
  spec.add_dependency "boto-rb-security", "= #{Boto::Storage::VERSION}"
  spec.add_dependency "marcel", "~> 2.1"
  spec.add_dependency "zeitwerk", "~> 2.7"
end
