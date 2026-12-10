# frozen_string_literal: true

require "minitest/autorun"
require "rack/mock"
require "securerandom"
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
# Fixed values for the tests only. BOTO_DEMO=1 turns the demo accounts on; the tests that need them off call the
# operations with demo_enabled: false, because one process boots the app once.
TEST_ENV = { "JWT_SECRET" => "test-jwt-secret-for-tasks-tests-only-0123456789abcdef", "BOTO_DEMO" => "1" }.freeze
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT, env: TEST_ENV)
APP = BOOT.app("tasks", env_name: "test")

# Accounts and requests built with the app's own repositories and token issuer.
module TaskSupport
  PASSWORD = "password-for-tests-1"
  TOKEN_SECONDS = 900

  def new_account(email: "user-#{SecureRandom.hex(6)}@example.test", demo: false, password: PASSWORD)
    Tasks::AccountRepository.create(name: "Ana", email:, demo:, password_digest: Boto::Security::Password.hash(password))
  end

  def http(method, path, body: nil, account: nil)
    env = { "CONTENT_TYPE" => "application/json" }
    env[:input] = JSON.generate(body) if body
    env["HTTP_AUTHORIZATION"] = "Bearer #{token_for(account)}" if account
    Rack::MockRequest.new(APP).request(method.to_s.upcase, path, env)
  end

  def json(response) = JSON.parse(response.body)

  def new_board(name: "Sprint 1", member: nil)
    board = Tasks::BoardRepository.create(name:)
    Tasks::MembershipRepository.create(board_id: board.id, account_id: member.id) if member
    board
  end

  def new_column(board, name: "To do", position: 0)
    Tasks::ColumnRepository.create(board_id: board.id, name:, position:)
  end

  def new_card(board, column, title: "Card", description: nil, position: 0)
    Tasks::CardRepository.create(board_id: board.id, column_id: column.id, title:, description:, position:)
  end

  # Subscribes to the board channel in the app's store, the way the stream of the board does.
  def listen(board)
    Tasks.app.plugin(:pubsub).store.subscribe([Tasks::Boards::Channel.for(board.id)], queue_size: 10)
  end

  private

  def token_for(account) = Tasks.app.plugin(:auth).issue_token({ sub: account.id }, expires_in: TOKEN_SECONDS)
end

# Every test runs in a transaction that is rolled back, so the rows of one test never reach the next.
module RollbackEachTest
  def run(...) = Tasks::AccountRepository.test_transaction { super }
end

Minitest::Test.include(TaskSupport)
Minitest::Test.prepend(RollbackEachTest)
