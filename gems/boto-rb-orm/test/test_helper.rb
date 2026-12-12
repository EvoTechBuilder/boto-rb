# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb-orm gem.
require "bundler/setup"
require "minitest/autorun"
require "boto/orm"
require "support/allocations"

module OrmTestHelper
  SQLITE_MEMORY_URL = "sqlite::memory:"

  def sqlite_url
    SQLITE_MEMORY_URL
  end

  # The PostgreSQL suite runs in CI (service container) and skips locally unless the variable is set.
  def postgres_url_or_skip(env: ENV)
    url = env["BOTO_TEST_POSTGRES_URL"]
    return url unless url.nil? || url.empty?

    skip "PostgreSQL not configured; set BOTO_TEST_POSTGRES_URL to run"
  end
end

Minitest::Test.include(OrmTestHelper)
Minitest::Test.include(AllocationHelper)
