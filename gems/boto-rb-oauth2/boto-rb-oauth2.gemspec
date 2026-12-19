# frozen_string_literal: true

require_relative "lib/boto/oauth2/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-oauth2"
  spec.version = Boto::OAuth2::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "OAuth 2.0 client for Boto: authorization with PKCE, token exchange and provider profiles over Async::HTTP."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + ["LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "async-http", "~> 0.105"
  spec.add_dependency "boto-rb", "= #{Boto::OAuth2::VERSION}"
  spec.add_dependency "jwt", "~> 3.0"
  spec.add_dependency "zeitwerk", "~> 2.7"
end
