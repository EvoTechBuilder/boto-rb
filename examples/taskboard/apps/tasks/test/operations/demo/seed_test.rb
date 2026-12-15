# frozen_string_literal: true

require "test_helper"

class Tasks::Demo::SeedTest < Minitest::Test
  DEMO_EMAIL = Tasks::Demo::Accounts.all.first[:login]

  def test_does_nothing_while_the_demo_is_off
    result = Tasks::Demo::Seed.call(env: {})

    assert_equal :demo_disabled, result.failure.code
    assert_equal 0, Tasks::AccountRepository.count(email: DEMO_EMAIL)
  end

  def test_running_twice_keeps_one_demo_account_and_one_board
    2.times { Tasks::Demo::Seed.call(env: TEST_ENV) }

    board = Tasks::BoardRepository.find_by(:name, Tasks::Demo::Seed::BOARD_NAME)
    demo = Tasks::AccountRepository.find_by(:email, DEMO_EMAIL)
    assert_equal 1, Tasks::AccountRepository.count(email: DEMO_EMAIL)
    assert_equal 1, Tasks::MembershipRepository.count(board_id: board.id, account_id: demo.id)
    assert demo.demo
  end

  def test_running_again_resets_a_changed_demo_password
    Tasks::Demo::Seed.call(env: TEST_ENV)
    demo = Tasks::AccountRepository.find_by(:email, DEMO_EMAIL)
    Tasks::AccountRepository.update(demo.id, password_digest: Boto::Security::Password.hash("changed-elsewhere"))

    Tasks::Demo::Seed.call(env: TEST_ENV)

    password = Tasks::Demo::Accounts.all.first[:password]
    assert Boto::Security::Password.verify(password, Tasks::AccountRepository.find!(demo.id).password_digest)
  end

  def test_seeds_the_columns_and_cards_of_the_demo_board_in_order
    board = Tasks::Demo::Seed.call(env: TEST_ENV).value

    assert_equal ["To do", "Doing", "Done"],
                 Tasks::ColumnRepository.where(board_id: board.id, order: :position).map(&:name)
    assert_equal 4, Tasks::CardRepository.count(board_id: board.id)
  end

  def test_running_twice_does_not_duplicate_columns_or_cards
    2.times { Tasks::Demo::Seed.call(env: TEST_ENV) }

    board = Tasks::BoardRepository.find_by(:name, Tasks::Demo::Seed::BOARD_NAME)
    assert_equal 3, Tasks::ColumnRepository.count(board_id: board.id)
    assert_equal 4, Tasks::CardRepository.count(board_id: board.id)
  end
end
