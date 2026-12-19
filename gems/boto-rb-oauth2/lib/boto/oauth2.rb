# frozen_string_literal: true

require "async/http"
require "boto"
require "zeitwerk"
require_relative "oauth2/errors"

module Boto
  # OAuth 2.0 client: provider HTTP, token exchange and profiles. Defined before the loader
  # so Zeitwerk sets up its children.
  module OAuth2
  end
end

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.inflector.inflect("oauth2" => "OAuth2")
# Loaded by require_relative above, and version.rb defines VERSION rather than a constant named Version.
loader.ignore("#{__dir__}/oauth2/errors.rb", "#{__dir__}/oauth2/version.rb")
loader.setup

[Boto::Operation, Boto::Endpoint, Boto::Middleware].each { it.include(Boto::OAuth2::Accessors) }
