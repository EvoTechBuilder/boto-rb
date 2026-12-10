# frozen_string_literal: true

require "test_helper"

class Tickets::Demo::SeedTest < Minitest::Test
  def test_seeds_one_customer_and_one_agent_as_demo_accounts
    Tickets::Demo::Seed.call(env: TEST_ENV)

    roles = Tickets::UserRepository.where(demo: true).map(&:role)

    assert_equal %w[agent customer], roles.sort
  end

  def test_running_it_again_keeps_the_same_rows
    Tickets::Demo::Seed.call(env: TEST_ENV)
    Tickets::Demo::Seed.call(env: TEST_ENV)

    assert_equal 2, Tickets::UserRepository.count(demo: true)
  end

  def test_does_nothing_without_boto_demo
    result = Tickets::Demo::Seed.call(env: {})

    assert_equal :demo_disabled, result.failure.code
    assert_equal 0, Tickets::UserRepository.count(demo: true)
  end
end
