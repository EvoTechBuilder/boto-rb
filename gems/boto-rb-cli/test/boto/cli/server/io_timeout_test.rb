# frozen_string_literal: true

require "test_helper"

class Boto::CLI::IoTimeoutTest < Minitest::Test
  DEFAULT = Boto::CLI::Server::DEFAULT_IO_TIMEOUT

  def test_default_is_30_seconds
    assert_equal 30, DEFAULT
    assert_equal DEFAULT, resolve(option: nil, env: {})
  end

  def test_option_beats_env
    assert_in_delta 4.5, resolve(option: 4.5, env: { "BOTO_IO_TIMEOUT" => "9" })
  end

  def test_env_is_read_when_the_option_is_missing
    assert_in_delta 12.0, resolve(option: nil, env: { "BOTO_IO_TIMEOUT" => "12" })
  end

  def test_empty_env_is_the_default
    assert_equal DEFAULT, resolve(option: nil, env: { "BOTO_IO_TIMEOUT" => "" })
  end

  def test_zero_negative_and_non_numeric_values_raise
    ["0", "-1", "abc"].each do |value|
      error = assert_raises(Boto::CLI::Error) { resolve(option: nil, env: { "BOTO_IO_TIMEOUT" => value }) }
      assert_equal %(invalid io timeout "#{value}" (a positive number of seconds)), error.message
    end
    assert_raises(Boto::CLI::Error) { resolve(option: 0.0, env: {}) }
  end

  private

  def resolve(option:, env:)
    Boto::CLI::Server.resolve_io_timeout(option: option, env: env)
  end
end
