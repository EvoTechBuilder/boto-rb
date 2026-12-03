# frozen_string_literal: true

require "test_helper"

class Boto::ClientIpTest < Minitest::Test
  PROXY = "10.1.2.3"
  CLIENT = "203.0.113.7"

  def client_ip(trusted_proxies: ["10.0.0.0/8"]) = Boto::ClientIp.new(trusted_proxies: trusted_proxies)

  def test_private_networks_are_the_loopback_private_and_link_local_ranges
    assert(%w[127.0.0.1 10.4.0.1 172.20.1.1 192.168.0.9 ::1 fd00::1].all? { Boto::ClientIp.private?(_1) })
    refute(%w[203.0.113.7 172.32.0.1 2001:db8::1 nonsense].any? { Boto::ClientIp.private?(_1) })
  end

  def test_trusting_the_private_networks_reads_the_client_behind_an_internal_proxy
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => "198.51.100.1, #{CLIENT}" }

    assert_equal CLIENT, client_ip(trusted_proxies: Boto::ClientIp::PRIVATE_NETWORKS).call(env)
  end

  def test_returns_remote_address_without_forwarded_header
    assert_equal CLIENT, client_ip.call("REMOTE_ADDR" => CLIENT)
  end

  def test_returns_nil_without_remote_address_or_header
    assert_nil client_ip.call({})
  end

  def test_reads_forwarded_header_from_a_trusted_proxy
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => CLIENT }

    assert_equal CLIENT, client_ip.call(env)
  end

  def test_ignores_forwarded_header_from_an_untrusted_neighbor
    env = { "REMOTE_ADDR" => CLIENT, "HTTP_X_FORWARDED_FOR" => "198.51.100.1" }

    assert_equal CLIENT, client_ip(trusted_proxies: ["10.0.0.0/8"]).call(env)
  end

  def test_ignores_forwarded_header_when_no_proxies_are_trusted
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => CLIENT }

    assert_equal PROXY, client_ip(trusted_proxies: []).call(env)
  end

  def test_ignores_forwarded_header_when_remote_address_is_invalid
    env = { "REMOTE_ADDR" => "not-an-ip", "HTTP_X_FORWARDED_FOR" => CLIENT }

    assert_equal "not-an-ip", client_ip.call(env)
  end

  def test_takes_the_rightmost_hop_that_is_not_a_trusted_proxy
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => "198.51.100.9, 10.9.9.9" }

    assert_equal "198.51.100.9", client_ip.call(env)
  end

  def test_falls_back_to_the_leftmost_hop_when_every_hop_is_trusted
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => "10.0.0.5, 10.9.9.9" }

    assert_equal "10.0.0.5", client_ip.call(env)
  end

  def test_falls_back_to_remote_address_when_the_header_is_empty
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => "" }

    assert_equal PROXY, client_ip.call(env)
  end

  def test_returns_an_invalid_hop_as_is_when_it_is_the_client
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => "#{CLIENT}, not-an-ip" }

    assert_equal "not-an-ip", client_ip.call(env)
  end

  def test_matches_cidr_and_single_address_proxies
    env = { "REMOTE_ADDR" => "192.168.1.1", "HTTP_X_FORWARDED_FOR" => CLIENT }

    assert_equal CLIENT, client_ip(trusted_proxies: ["192.168.1.0/24"]).call(env)
    assert_equal CLIENT, client_ip(trusted_proxies: ["192.168.1.1"]).call(env)
    assert_equal "192.168.1.1", client_ip(trusted_proxies: ["192.168.2.0/24"]).call(env)
  end

  def test_accepts_ipaddr_proxies
    env = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => CLIENT }

    assert_equal CLIENT, client_ip(trusted_proxies: [IPAddr.new("10.0.0.0/8")]).call(env)
  end

  def test_rejects_trusted_proxies_that_is_not_an_array
    error = assert_raises(ArgumentError) { client_ip(trusted_proxies: "10.0.0.0/8") }

    assert_equal "trusted_proxies must be an Array", error.message
  end

  def test_rejects_invalid_trusted_proxy_entries
    assert_raises(IPAddr::Error) { client_ip(trusted_proxies: ["not-an-ip"]) }
  end
end
