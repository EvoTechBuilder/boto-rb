# frozen_string_literal: true

require "test_helper"

class ConfigurationTrustedProxiesTest < Minitest::Test
  PROXY = "10.1.2.3"
  CLIENT = "203.0.113.7"

  def config = Boto::Configuration.new(env_name: "test")

  def forwarded_from(proxy) = { "REMOTE_ADDR" => proxy, "HTTP_X_FORWARDED_FOR" => CLIENT }

  def test_client_ip_rule_defaults_to_the_private_networks
    rule = config.client_ip_rule

    assert_kind_of Boto::ClientIp, rule
    assert_equal CLIENT, rule.call(forwarded_from(PROXY))
    assert_equal "198.51.100.9", config.client_ip_rule.call(forwarded_from("198.51.100.9"))
  end

  def test_trusted_proxies_sets_the_rule_with_cidr_and_addresses
    rule = config.trusted_proxies(%w[198.51.100.0/24 192.0.2.5]).client_ip_rule

    assert_equal CLIENT, rule.call(forwarded_from("198.51.100.9"))
    assert_equal CLIENT, rule.call(forwarded_from("192.0.2.5"))
    assert_equal PROXY, rule.call(forwarded_from(PROXY))
  end

  def test_trusted_proxies_accepts_ipaddr_entries
    rule = config.trusted_proxies([IPAddr.new("10.0.0.0/8")]).client_ip_rule

    assert_equal CLIENT, rule.call(forwarded_from(PROXY))
  end

  def test_trusted_proxies_accepts_an_empty_list
    assert_equal "10.1.2.3", config.trusted_proxies([]).client_ip_rule.call(forwarded_from(PROXY))
  end

  def test_trusted_proxies_is_a_chainable_declaration
    configuration = config

    assert_same configuration, configuration.trusted_proxies(%w[10.0.0.0/8])
  end

  def test_trusted_proxies_rejects_a_value_that_is_not_an_array
    ["10.0.0.0/8", nil, { "10.0.0.0/8" => true }].each do |value|
      error = assert_raises(ArgumentError) { config.trusted_proxies(value) }

      assert_equal "trusted_proxies expects an Array of IP addresses or CIDR ranges", error.message
    end
  end

  def test_trusted_proxies_rejects_an_entry_that_is_not_an_address
    ["nonsense", "10.0.0.0/33", 10, nil].each do |entry|
      error = assert_raises(ArgumentError) { config.trusted_proxies(["10.0.0.0/8", entry]) }

      assert_equal "trusted_proxies: #{entry.inspect} is not an IP address or CIDR range", error.message
    end
  end

  def test_trusted_proxies_after_the_build_is_an_error
    configuration = config
    configuration.plugins

    assert_raises(ArgumentError) { configuration.trusted_proxies(%w[10.0.0.0/8]) }
  end
end
