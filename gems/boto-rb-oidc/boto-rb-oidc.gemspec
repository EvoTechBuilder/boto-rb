# frozen_string_literal: true

require_relative "lib/boto/oidc/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-oidc"
  spec.version = Boto::Oidc::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "OpenID Connect for Boto: discovery, id_token validation and login over boto-rb-oauth2."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + ["LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "boto-rb", "= #{Boto::Oidc::VERSION}"
  spec.add_dependency "boto-rb-oauth2", "= #{Boto::Oidc::VERSION}"
  spec.add_dependency "boto-rb-security", "= #{Boto::Oidc::VERSION}"
  spec.add_dependency "jwt", "~> 3.0"
  spec.add_dependency "zeitwerk", "~> 2.7"
end
