# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "boto-ui-testkit"
  spec.version = "0.0.0"
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "Test-only UI kit for the boto-rb-web e2e suite."
  spec.required_ruby_version = ">= 3.4"

  spec.files = Dir["lib/**/*"].select { |path| File.file?(path) }
  spec.require_paths = ["lib"]
  spec.metadata["rubygems_mfa_required"] = "true"
end
