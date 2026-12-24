# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb-jobs gem.
require "bundler/setup"
require "minitest/autorun"
require "boto/jobs"
require_relative "support/fixed_clock"
require_relative "support/job_databases"

module JobsTestHelper
  SQLITE_MEMORY_URL = "sqlite::memory:"

  # The PostgreSQL tests run in CI (service container) and skip locally unless the variable is set.
  def postgres_url_or_skip(env: ENV)
    url = env["BOTO_TEST_POSTGRES_URL"]
    return url unless url.nil? || url.empty?

    skip "PostgreSQL not configured; set BOTO_TEST_POSTGRES_URL to run"
  end
end

Minitest::Test.include(JobsTestHelper)
