# frozen_string_literal: true

require_relative "lib/boto/scalar/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-scalar"
  spec.version = Boto::Scalar::VERSION
  spec.authors = ["Evo Tech Builder"]
  # The gem is MIT; the vendored Scalar (vendor/scalar) is MIT as well.
  spec.license = "MIT"
  spec.summary = "Scalar API reference for Boto apps, served by the :scalar plugin."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + Dir["assets/**/*"] + Dir["vendor/**/*"] + ["LICENSE", "README.md"]
  spec.require_paths = ["lib"]

  spec.add_dependency "boto-rb", "= #{Boto::Scalar::VERSION}"
  spec.add_development_dependency "boto-rb-security", "= #{Boto::Scalar::VERSION}"
end
