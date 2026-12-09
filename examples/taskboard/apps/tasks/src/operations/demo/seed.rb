# frozen_string_literal: true

# Idempotent: running it again keeps the same rows and resets the demo passwords to the ones in Tasks::Demo::Accounts.
class Tasks::Demo::Seed < Boto::Operation
  BOARD_NAME = "Demo sprint"

  def initialize(env:)
    super()
    @env = env
  end

  def call
    return failure(:demo_disabled, "set BOTO_DEMO=1 to seed the demo accounts") unless Tasks::Demo::Accounts.enabled?(@env)

    board = Tasks::BoardRepository.find_by(:name, BOARD_NAME) || Tasks::BoardRepository.create(name: BOARD_NAME)
    Tasks::Demo::Accounts.all.each { |entry| join(board, upsert_account(entry)) }
    board
  end

  private

  def upsert_account(entry)
    attrs = { name: entry[:name], demo: true, password_digest: Boto::Security::Password.hash(entry[:password]) }
    account = Tasks::AccountRepository.find_by(:email, entry[:login])
    return Tasks::AccountRepository.update(account.id, **attrs) if account

    Tasks::AccountRepository.create(email: entry[:login], **attrs)
  end

  def join(board, account)
    return if Tasks::MembershipRepository.member?(board_id: board.id, account_id: account.id)

    Tasks::MembershipRepository.create(board_id: board.id, account_id: account.id)
  end
end
