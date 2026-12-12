# frozen_string_literal: true

require_relative "lib/boto/web/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-web"
  spec.version = Boto::Web::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "Stateful views and components for Boto: server-rendered pages that react in the browser."
  spec.description = "Stateful views and components for Boto: server-rendered pages that react in the browser."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = (Dir["lib/**/*"] + Dir["assets/**/*"]).select { |path| File.file?(path) } + ["LICENSE", "README.md"]
  spec.require_paths = ["lib"]

  spec.add_dependency "bigdecimal", ">= 3.1"
  spec.add_dependency "boto-rb", "= #{Boto::Web::VERSION}"
  spec.add_dependency "boto-rb-security", "= #{Boto::Web::VERSION}"
end
