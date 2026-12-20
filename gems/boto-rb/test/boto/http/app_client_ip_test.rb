# frozen_string_literal: true

require "test_helper"
require "stringio"

module AppClientIpShop; end

module AppClientIpPlugins
  # Stands in for :rate_limit: answers client_ip with the rule it was given (nil means no own trusted_proxies).
  class RateLimit < Boto::Plugin
    attr_reader :client_ip

    def initialize(client_ip: nil, **)
      super(env_name: "production")
      @client_ip = client_ip
    end
  end
end

class AppClientIpTest < Minitest::Test
  PROXY = "10.1.2.3"
  CLIENT = "203.0.113.7"
  PROXY_ENV = { "REMOTE_ADDR" => PROXY, "HTTP_X_FORWARDED_FOR" => CLIENT }.freeze

  def app(plugins: [], client_ip_rule: nil)
    options = { namespace: AppClientIpShop, plugins: plugins, env_name: "production", error_output: StringIO.new }
    options[:client_ip_rule] = client_ip_rule if client_ip_rule
    Boto::App.new(**options)
  end

  def configured(trusted_proxies) = Boto::ClientIp.new(trusted_proxies: trusted_proxies)

  def test_without_plugin_uses_the_configured_rule
    rule = configured(["10.0.0.0/8"])

    assert_same rule, app(client_ip_rule: rule).client_ip
    assert_equal CLIENT, app(client_ip_rule: rule).client_ip.call(PROXY_ENV)
  end

  def test_without_plugin_or_configuration_uses_the_private_networks
    assert_equal CLIENT, app.client_ip.call(PROXY_ENV)
  end

  def test_plugin_rule_wins_over_the_configured_one
    plugin_rule = configured([])
    rule = app(plugins: [AppClientIpPlugins::RateLimit.new(client_ip: plugin_rule, env_name: "production")],
               client_ip_rule: configured(["10.0.0.0/8"]))

    assert_same plugin_rule, rule.client_ip
    assert_equal PROXY, rule.client_ip.call(PROXY_ENV)
  end

  def test_plugin_without_own_rule_falls_back_to_the_configured_one
    plugin = AppClientIpPlugins::RateLimit.new(client_ip: nil, env_name: "production")
    rule = configured(["10.0.0.0/8"])

    assert_same rule, app(plugins: [plugin], client_ip_rule: rule).client_ip
  end

  def test_exposes_the_heartbeat_of_the_stream_settings
    settings = Boto::Configuration::Streams::DEFAULTS.with(heartbeat: 5)
    app = Boto::App.new(namespace: AppClientIpShop, env_name: "production", error_output: StringIO.new,
                        streams: settings)

    assert_equal 5, app.stream_heartbeat
  end
end
