# frozen_string_literal: true

require_relative "lib/boto/management_ui/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-management-ui"
  spec.version = Boto::ManagementUi::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "The Boto management UI: the panel of a solution's services and the monitor, on its own port."
  spec.description = "The Boto management UI: the panel of a solution's services and the monitor, on its own port."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = (Dir["lib/**/*"] + Dir["db/**/*.rb"]).select { |path| File.file?(path) } + ["LICENSE", "README.md"]
  spec.require_paths = ["lib"]

  spec.add_dependency "boto-rb", "= #{Boto::ManagementUi::VERSION}"
  spec.add_dependency "boto-rb-data", "= #{Boto::ManagementUi::VERSION}"
  spec.add_dependency "boto-rb-security", "= #{Boto::ManagementUi::VERSION}"

  spec.add_development_dependency "boto-rb-telemetry", "= #{Boto::ManagementUi::VERSION}"
end
