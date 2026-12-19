# frozen_string_literal: true

require "test_helper"
require_relative "../../support/resource_server_fixtures"

# The same RS256 token through :jwt and through :oidc: the per-request allocations of :oidc stay within a
# small margin of :jwt. The margin is the one object of the iat verifier, the only extra check of the request.
class Boto::Authentication::OidcAllocationTest < Minitest::Test
  include ResourceServerFixtures

  CALLS = 1_000
  # The lowest of a few rounds: YJIT may allocate a stray object of its own in one of them.
  ROUNDS = 3
  MARGIN = 2

  def test_request_allocates_no_more_than_jwt_plus_the_iat_check
    env = bearer_env(sign(access_claims))
    jwt_cost = per_call(jwt_strategy, env)
    oidc_cost = per_call(oidc_strategy, env)

    assert_operator oidc_cost, :<=, jwt_cost + MARGIN, "jwt: #{jwt_cost}, oidc: #{oidc_cost}"
  end

  def test_known_kid_request_makes_no_http
    http = routed_http
    strategy = oidc_strategy(http: http).load!
    calls = http.calls.size

    CALLS.times { strategy.call(bearer_env(sign(access_claims))) }

    assert_equal calls, http.calls.size
  end

  private

  def jwt_strategy
    Boto::Authentication::Jwt.new(algorithms: ["RS256"], public_key: JwksFixtures::RSA_KEY.public_key.to_pem,
                                  issuer: ISSUER, audience: AUDIENCE)
  end

  def oidc_strategy(http: routed_http)
    Boto::Authentication::Oidc.new(issuer: ISSUER, audience: AUDIENCE, jwks_uri: JWKS_URL, http: http).load!
  end

  def per_call(strategy, env)
    strategy.call(env)
    totals = Array.new(ROUNDS) { allocations_during { CALLS.times { strategy.call(env) } } }
    totals.min.fdiv(CALLS)
  end

  def allocations_during
    GC.disable
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  ensure
    GC.enable
  end
end
