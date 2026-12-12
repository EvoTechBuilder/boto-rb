# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb gem.
require "bundler/setup"
require "minitest/autorun"
require "boto/database"
require_relative "support/memory_pool"
require_relative "support/sql_capture"
require_relative "support/schema_probe"
require_relative "support/file_pool"

# Namespaces the plugin tests attach to, so the plugin registers under a real module.
module DatabaseTestShop
end
