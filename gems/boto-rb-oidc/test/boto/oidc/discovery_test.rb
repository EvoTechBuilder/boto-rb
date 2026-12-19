# frozen_string_literal: true

require "test_helper"

class DiscoveryTest < Minitest::Test
  ISSUER = "https://login.example.com"
  FakeHttp = Struct.new(:response) do
    attr_reader :urls

    def get(url, **)
      (@urls ||= []) << url
      response
    end
  end
  Clock = Struct.new(:now)
  Reply = Boto::OAuth2::HttpClient::Response

  def metadata(**changes)
    {
      "issuer" => ISSUER,
      "authorization_endpoint" => "https://login.example.com/authorize",
      "token_endpoint" => "https://login.example.com/token",
      "userinfo_endpoint" => "https://login.example.com/userinfo",
      "jwks_uri" => "https://login.example.com/jwks"
    }.merge(changes.transform_keys(&:to_s))
  end

  def reply(body = metadata, status: 200, headers: {})
    Reply.new(status: status, headers: headers, body: body)
  end

  def discovery(http, clock: Clock.new(Time.at(0)), **)
    Boto::Oidc::Discovery.new(issuer: ISSUER, http:, clock:, **)
  end

  def test_reads_the_well_known_url_and_returns_the_endpoints
    http = FakeHttp.new(reply)

    document = discovery(http).document

    assert_equal ["#{ISSUER}/.well-known/openid-configuration"], http.urls
    assert_equal ISSUER, document.issuer
    assert_equal "https://login.example.com/token", document.token_endpoint
    assert_nil document.revocation_endpoint
  end

  def test_trailing_slash_issuer_does_not_double_the_slash
    http = FakeHttp.new(reply(metadata.merge("issuer" => "#{ISSUER}/")))

    Boto::Oidc::Discovery.new(issuer: "#{ISSUER}/", http: http).document

    assert_equal ["#{ISSUER}/.well-known/openid-configuration"], http.urls
  end

  def test_custom_discovery_url_is_used
    http = FakeHttp.new(reply)

    discovery(http, discovery: "https://idp.example.com/meta").document

    assert_equal ["https://idp.example.com/meta"], http.urls
  end

  def test_issuer_that_differs_raises_discovery_error
    http = FakeHttp.new(reply(metadata("issuer" => "#{ISSUER}/")))

    error = assert_raises(Boto::Oidc::DiscoveryError) { discovery(http).document }
    assert_match(/issuer does not match/, error.message)
  end

  def test_http_endpoint_from_discovery_raises
    http = FakeHttp.new(reply(metadata("token_endpoint" => "http://login.example.com/token")))

    assert_raises(Boto::Oidc::DiscoveryError) { discovery(http).document }
  end

  def test_http_endpoint_is_accepted_when_the_client_allows_the_scheme
    http = FakeHttp.new(reply(metadata("token_endpoint" => "http://login.example.com/token")))

    document = discovery(http, scheme_allowed: ->(uri) { %w[http https].include?(uri.scheme) }).document

    assert_equal "http://login.example.com/token", document.token_endpoint
  end

  def test_http_override_raises_at_boot
    error = assert_raises(ArgumentError) do
      discovery(FakeHttp.new(reply), overrides: { token_endpoint: "http://login.example.com/token" })
    end
    assert_match(/token_endpoint/, error.message)
  end

  def test_override_wins_over_discovery
    http = FakeHttp.new(reply)

    document = discovery(http, overrides: { token_endpoint: "https://proxy.example.com/token" }).document

    assert_equal "https://proxy.example.com/token", document.token_endpoint
    assert_equal "https://login.example.com/jwks", document.jwks_uri
  end

  def test_nil_override_keeps_the_discovery_value
    document = discovery(FakeHttp.new(reply), overrides: { token_endpoint: nil }).document

    assert_equal "https://login.example.com/token", document.token_endpoint
  end

  def test_unknown_override_raises_at_boot
    assert_raises(ArgumentError) do
      discovery(FakeHttp.new(reply), overrides: { tokne_endpoint: "https://x.example.com/token" })
    end
  end

  def test_discovery_false_without_jwks_uri_raises_at_boot
    http = FakeHttp.new(reply)
    overrides = { authorization_endpoint: "https://a.example.com", token_endpoint: "https://t.example.com" }

    error = assert_raises(ArgumentError) { discovery(http, discovery: false, overrides: overrides) }

    assert_match(/jwks_uri/, error.message)
    assert_nil http.urls
  end

  def test_discovery_false_with_the_required_endpoints_builds_without_http
    http = FakeHttp.new(reply)
    overrides = {
      authorization_endpoint: "https://a.example.com/authorize",
      token_endpoint: "https://a.example.com/token",
      jwks_uri: "https://a.example.com/jwks"
    }

    document = discovery(http, discovery: false, overrides: overrides).document

    assert_equal "https://a.example.com/jwks", document.jwks_uri
    assert_nil document.userinfo_endpoint
    assert_nil http.urls
  end

  def test_fixed_ttl_is_used_for_the_cache
    http = FakeHttp.new(reply(headers: { "cache-control" => "max-age=900" }))
    clock = Clock.new(Time.at(0))
    cached = discovery(http, clock: clock, ttl: 60)
    cached.document

    clock.now = Time.at(59)
    cached.document
    clock.now = Time.at(60)
    cached.document

    assert_equal 2, http.urls.size
  end

  def test_cache_control_below_the_minimum_becomes_five_minutes
    assert_ttl_seconds(headers: { "Cache-Control" => "public, max-age=10" }, expected: 300)
  end

  def test_cache_control_above_the_maximum_becomes_a_day
    assert_ttl_seconds(headers: { "cache-control" => "max-age=999999" }, expected: 86_400)
  end

  def test_cache_control_inside_the_limits_is_used_as_is
    assert_ttl_seconds(headers: { "cache-control" => "max-age=3600" }, expected: 3600)
  end

  def test_missing_cache_control_uses_the_minimum
    assert_ttl_seconds(headers: {}, expected: 300)
  end

  def test_second_call_inside_the_ttl_does_not_reach_http
    http = FakeHttp.new(reply)
    clock = Clock.new(Time.at(0))
    cached = discovery(http, clock: clock)

    first = cached.document
    clock.now = Time.at(299)

    assert_same first, cached.document
    assert_equal 1, http.urls.size
  end

  def test_non_200_answer_raises_without_the_body
    http = FakeHttp.new(reply("secret-body", status: 500))

    error = assert_raises(Boto::Oidc::DiscoveryError) { discovery(http).document }

    assert_match(/500/, error.message)
    refute_includes error.message, "secret-body"
  end

  def test_body_that_is_not_an_object_raises
    http = FakeHttp.new(reply(%w[not an object]))

    assert_raises(Boto::Oidc::DiscoveryError) { discovery(http).document }
  end

  def test_missing_required_endpoint_raises
    http = FakeHttp.new(reply(metadata.except("jwks_uri")))

    error = assert_raises(Boto::Oidc::DiscoveryError) { discovery(http).document }

    assert_match(/jwks_uri/, error.message)
  end

  def test_document_carries_what_the_provider_announces
    announced = metadata(token_endpoint_auth_methods_supported: %w[client_secret_post],
                         id_token_signing_alg_values_supported: %w[RS256 ES256],
                         authorization_response_iss_parameter_supported: true)

    document = discovery(FakeHttp.new(reply(announced))).document

    assert_equal %w[client_secret_post], document.token_auth_methods
    assert_equal %w[RS256 ES256], document.id_token_algorithms
    assert document.iss_parameter
  end

  def test_what_the_provider_does_not_announce_is_nil
    document = discovery(FakeHttp.new(reply)).document

    assert_nil document.token_auth_methods
    assert_nil document.id_token_algorithms
    assert_nil document.iss_parameter
  end

  def test_a_malformed_announcement_is_ignored
    announced = metadata(token_endpoint_auth_methods_supported: "client_secret_basic",
                         authorization_response_iss_parameter_supported: "yes")

    document = discovery(FakeHttp.new(reply(announced))).document

    assert_nil document.token_auth_methods
    assert_nil document.iss_parameter
  end

  def test_discovery_off_leaves_the_announced_fields_nil
    overrides = {
      authorization_endpoint: "https://login.example.com/authorize",
      token_endpoint: "https://login.example.com/token", jwks_uri: "https://login.example.com/jwks"
    }
    document = discovery(FakeHttp.new(reply), discovery: false, overrides:).document

    assert_nil document.id_token_algorithms
  end

  private

  def assert_ttl_seconds(headers:, expected:)
    http = FakeHttp.new(reply(headers: headers))
    clock = Clock.new(Time.at(0))
    cached = discovery(http, clock: clock)
    cached.document

    clock.now = Time.at(expected - 1)
    cached.document
    assert_equal 1, http.urls.size

    clock.now = Time.at(expected)
    cached.document
    assert_equal 2, http.urls.size
  end
end
