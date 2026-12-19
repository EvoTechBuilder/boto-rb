# frozen_string_literal: true

require "boto"
require "boto/oauth2"
require "boto/security" # defines the Boto::Authentication class before this loader sees lib/boto/authentication
require "zeitwerk"
require_relative "oidc/errors"

module Boto
  # OpenID Connect provider: discovery and id_token checks. Defined before the loader
  # so Zeitwerk sets up its children.
  module Oidc
  end
end

loader = Zeitwerk::Loader.for_gem_extension(Boto)
# Loaded by require_relative above, and version.rb defines VERSION rather than a constant named Version.
loader.ignore("#{__dir__}/oidc/errors.rb", "#{__dir__}/oidc/version.rb")
loader.setup

Boto::Endpoint.include(Boto::Oidc::EndpointHelpers)
