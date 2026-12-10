# frozen_string_literal: true

require "test_helper"

class KitchenDemoSeedTest < Minitest::Test
  def test_seeds_the_menu_across_the_three_stations
    Kitchen::Demo::Seed.call(env: TEST_ENV)

    stations = Kitchen::DishRepository.all.map(&:station)
    assert_equal Kitchen::Dish::STATIONS.sort, stations.uniq.sort
    assert_equal 8, Kitchen::DishRepository.count
  end

  def test_running_it_twice_keeps_the_same_rows
    Kitchen::Demo::Seed.call(env: TEST_ENV)
    Kitchen::Demo::Seed.call(env: TEST_ENV)

    assert_equal 8, Kitchen::DishRepository.count
    assert_equal 2, Kitchen::UserRepository.count(demo: true)
  end

  def test_creates_the_demo_accounts_with_the_demo_password_and_roles
    Kitchen::Demo::Seed.call(env: TEST_ENV)

    cook = Kitchen::UserRepository.find_by(:email, "cook@kitchen.example")
    assert_equal "cook", cook.role
    assert cook.demo
    assert Boto::Security::Password.verify(Kitchen::Demo::Accounts::PASSWORD, cook.password_digest)
  end

  def test_the_demo_accounts_are_not_created_while_the_demo_is_off
    Kitchen::Demo::Seed.call(env: {})

    assert_equal 0, Kitchen::UserRepository.count(demo: true)
    assert_equal 8, Kitchen::DishRepository.count
  end
end
