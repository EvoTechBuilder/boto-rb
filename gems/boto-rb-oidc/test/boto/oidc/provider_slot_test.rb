# frozen_string_literal: true

require "test_helper"
require_relative "../../support/oidc_app_fixtures"

class ProviderSlotTest < Minitest::Test
  RETRY = 30

  # Fails the first loads, then loads the provider like the real client would. calls counts the loads: the discovery
  # requests, not the JWKS one that follows each of them.
  class FlakyFactory
    DISCOVERY = "/.well-known/"
    attr_reader :calls

    def initialize(failures)
      @failures = failures
      @calls = 0
    end

    def call(uri)
      @calls += 1 if uri.to_s.include?(DISCOVERY)
      raise Boto::OAuth2::Error, "provider is down" if @calls <= @failures

      LoginHelpers::FormClient.new(OidcAppFixtures.oidc_provider)
    end
  end

  def test_a_failed_load_is_not_retried_before_the_interval
    factory = FlakyFactory.new(1)
    clock = OidcAppFixtures::Clock.new(Time.at(0))
    slot = slot_for(factory, clock)

    slot.start
    clock.now = Time.at(RETRY - 1)

    refute_predicate slot, :ready?
    assert_equal 1, factory.calls
  end

  def test_the_next_use_after_the_interval_retries_and_then_is_ready
    factory = FlakyFactory.new(1)
    clock = OidcAppFixtures::Clock.new(Time.at(0))
    slot = slot_for(factory, clock)

    slot.start
    clock.now = Time.at(RETRY)

    assert_predicate slot, :ready?
    assert_equal 2, factory.calls
    assert_nil slot.error
  end

  def test_a_loaded_provider_is_not_loaded_again
    factory = FlakyFactory.new(0)
    clock = OidcAppFixtures::Clock.new(Time.at(0))
    slot = slot_for(factory, clock)

    slot.start
    clock.now = Time.at(RETRY * 10)
    slot.ready?

    assert_equal 1, factory.calls
  end

  def test_the_error_is_kept_as_its_class_name_only
    slot = slot_for(FlakyFactory.new(1), OidcAppFixtures::Clock.new(Time.at(0)))

    slot.start

    assert_equal "Boto::OAuth2::Error", slot.error
  end

  def test_login_and_loaded_are_nil_while_the_provider_is_down
    slot = slot_for(FlakyFactory.new(1), OidcAppFixtures::Clock.new(Time.at(0)))

    slot.start

    assert_nil slot.login
    assert_nil slot.loaded
  end

  private

  def slot_for(factory, clock)
    config = Boto::Oidc::ProviderConfig.build(provider: :corp, options: OidcAppFixtures.oidc_options)
    Boto::Oidc::ProviderSlot.new(name: :corp, config:, client_factory: factory.method(:call), clock:,
                                 retry_interval: RETRY)
  end
end
