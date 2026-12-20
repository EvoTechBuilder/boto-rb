# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunIoTimeoutTest < Minitest::Test
  include RunCommandHelpers

  def test_io_timeout_defaults_to_30_seconds
    assert_equal 0, run_command(%w[--no-reload])

    assert_in_delta 30.0, @io_timeout
  end

  def test_io_timeout_flag_reaches_the_server
    assert_equal 0, run_command(%w[--no-reload --io-timeout 5])

    assert_in_delta 5.0, @io_timeout
  end

  def test_io_timeout_env_reaches_the_server
    assert_equal 0, run_command(%w[--no-reload], env: { "BOTO_IO_TIMEOUT" => "6" })

    assert_in_delta 6.0, @io_timeout
  end

  def test_io_timeout_flag_beats_env
    assert_equal 0, run_command(%w[--no-reload --io-timeout 2], env: { "BOTO_IO_TIMEOUT" => "6" })

    assert_in_delta 2.0, @io_timeout
  end

  def test_invalid_io_timeout_flag_raises
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--io-timeout 0]) }
    assert_equal %(invalid io timeout "0.0" (a positive number of seconds)), error.message
  end

  def test_invalid_io_timeout_env_raises
    error = assert_raises(Boto::CLI::Error) { run_command([], env: { "BOTO_IO_TIMEOUT" => "soon" }) }
    assert_equal %(invalid io timeout "soon" (a positive number of seconds)), error.message
  end
end
