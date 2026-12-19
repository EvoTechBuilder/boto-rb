# frozen_string_literal: true

require "test_helper"
require_relative "../../support/jwks_fixtures"

# The read path of every API request: a known kid is a Hash lookup, so it allocates nothing.
class KeySetAllocationTest < Minitest::Test
  include JwksFixtures

  KID = "rsa-1"
  CALLS = 1_000
  # The lowest of a few rounds: YJIT may allocate a stray object of its own in one of them.
  ROUNDS = 3

  def test_known_kid_allocates_nothing
    keys = loaded_key_set
    keys.key(KID)

    totals = Array.new(ROUNDS) { allocations_during { CALLS.times { keys.key(KID) } } }

    assert_equal 0, totals.min
  end

  private

  def loaded_key_set
    keys = Boto::Oidc::KeySet.new(http: FakeHttp.new(jwks_reply(jwk(RSA_KEY, KID))), jwks_uri: JWKS_URL)
    keys.refresh!
    keys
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
