# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb gem.
require "bundler/setup"
require "minitest/autorun"
require "boto/database"

# Namespaces the plugin tests attach to, so the plugin registers under a real module.
module DatabaseTestShop
end
