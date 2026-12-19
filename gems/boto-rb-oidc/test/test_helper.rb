# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb-oidc gem.
require "bundler/setup"
require "minitest/autorun"
require "boto/oidc"
