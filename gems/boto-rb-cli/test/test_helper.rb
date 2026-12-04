# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb gem.
require "bundler/setup"
require "minitest/autorun"
require "boto/cli"

# The bundle ships the management UI companion; the CLI tests start without the companions of the gems.
Boto::CLI::Companion.gem_files = []
