# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateCliTest < Minitest::Test
  include GenerateCommandHelpers

  def test_missing_arguments_show_usage
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo]) }

    assert_equal Boto::CLI::Commands::Generate::USAGE, error.message
  end

  def test_invalid_field_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product price]) }

    assert_equal %(invalid field "price" (use name:type, e.g. price:float)), error.message
  end

  def test_invalid_name_is_an_error_and_writes_nothing
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo ../x]) }

    assert_equal %(invalid name "../x" (use lowercase snake_case, folders with /)), error.message
    assert_empty @out.string
  end

  def test_runner_resolves_the_g_alias
    assert_equal 0, runner.run(%w[g schema catalogo product --skip-tests])

    assert_equal "create #{SCHEMA_PATH}\n", @out.string
    assert File.exist?(File.join(@dir, SCHEMA_PATH))
  end

  def test_help_lists_generate_and_describes_the_alias
    assert_equal 0, runner.run(%w[help])
    assert_match(/^  generate\s+Generate a schema/, @out.string)

    @out = StringIO.new
    assert_equal 0, runner.run(%w[help g])
    assert_equal "#{Boto::CLI::Commands::Generate.help}\n", @out.string
  end
end
