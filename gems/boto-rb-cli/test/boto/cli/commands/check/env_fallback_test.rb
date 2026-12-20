# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckEnvFallbackTest < Minitest::Test
  include CheckCommandHelpers

  KEY = "BOTO_CHECK_FALLBACK_TEST_KEY"
  CORS_WITH_KEY = <<~RUBY.freeze
    Boto::Plugin.configure do |plugin|
      plugin.use :cors, origins: [plugin.env.fetch("#{KEY}")]
    end
  RUBY
  WARNING = [
    "apps/orders/config reads #{KEY}, which production does not set here; ",
    "checked with the values of development's .env files."
  ].join.freeze

  def test_key_only_in_the_development_files_passes_with_the_warning
    refute ENV.key?(KEY)
    Dir.mktmpdir do |cwd|
      prepare_orders(cwd)
      write(cwd, "apps/orders/.env.development.local", "#{KEY}=https://corp.example\n")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "#{WARNING}\n", err
    end
  end

  def test_key_in_no_file_fails_with_the_hint_and_no_warning
    Dir.mktmpdir do |cwd|
      prepare_orders(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "apps/orders/config could not be evaluated: key not found: \"#{KEY}\""
      refute_includes err, "which production does not set here"
    end
  end

  private

  def prepare_orders(cwd)
    write_solution(cwd)
    write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
    write(cwd, "apps/orders/config/plugins.rb", CORS_WITH_KEY)
    sync_projects_gemfile(cwd)
  end
end
