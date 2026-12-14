# frozen_string_literal: true

require_relative "lib/boto/storage/s3/version"

Gem::Specification.new do |spec|
  spec.name = "boto-rb-storage-s3"
  spec.version = Boto::Storage::S3::VERSION
  spec.authors = ["Evo Tech Builder"]
  spec.license = "MIT"
  spec.summary = "S3 and Cloudflare R2 services for Boto storage, with presigned URLs and checksums."
  spec.homepage = "https://github.com/EvoTechBuilder/boto-rb"
  spec.required_ruby_version = ">= 3.4"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb"] + ["LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "aws-sdk-s3", "~> 1.0"
  spec.add_dependency "boto-rb-storage", "= #{Boto::Storage::S3::VERSION}"
  spec.add_dependency "zeitwerk", "~> 2.7"
end
