# frozen_string_literal: true

require "test_helper"

class Boto::CLI::MonitorTokenTest < Minitest::Test
  TOKEN = "generated-token"
  GENERATOR = -> { TOKEN }
  NO_TOKEN = {}.freeze
  SET_TOKEN = { "BOTO_MONITOR_TOKEN" => "already-set" }.freeze
  EMPTY_TOKEN = { "BOTO_MONITOR_TOKEN" => "" }.freeze

  def test_non_loopback_host_without_a_token_generates_one
    assert_equal({ "BOTO_MONITOR_TOKEN" => TOKEN }, variables(host: "0.0.0.0"))
  end

  def test_loopback_hosts_generate_nothing
    %w[127.0.0.1 127.0.0.2 localhost ::1].each do |host|
      assert_empty variables(host: host), host
    end
  end

  def test_a_token_in_any_source_is_kept
    assert_empty variables(host: "0.0.0.0", sources: [NO_TOKEN, SET_TOKEN])
  end

  def test_an_empty_token_counts_as_unset
    assert_equal({ "BOTO_MONITOR_TOKEN" => TOKEN }, variables(host: "0.0.0.0", sources: [EMPTY_TOKEN]))
  end

  def test_the_default_generator_makes_a_hex_token_of_64_characters
    token = Boto::CLI::Server::MonitorToken.new.variables(host: "0.0.0.0", sources: [])["BOTO_MONITOR_TOKEN"]
    assert_match(/\A\h{64}\z/, token)
  end

  private

  def variables(host:, sources: [NO_TOKEN])
    Boto::CLI::Server::MonitorToken.new(generator: GENERATOR).variables(host: host, sources: sources)
  end
end
