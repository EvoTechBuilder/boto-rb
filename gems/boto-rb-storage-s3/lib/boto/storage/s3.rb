# frozen_string_literal: true

require "aws-sdk-s3"
require "boto/storage"
require "zeitwerk"

module Boto
  module Storage
    # S3 and Cloudflare R2 services for config/storage.yml. Defined before the loader so Zeitwerk sets up its children.
    module S3
    end
  end
end

loader = Zeitwerk::Loader.for_gem_extension(Boto::Storage)
loader.setup

Boto::Storage::Service.register("S3", Boto::Storage::S3::Service)
Boto::Storage::Service.register("R2", Boto::Storage::S3::R2Service)
