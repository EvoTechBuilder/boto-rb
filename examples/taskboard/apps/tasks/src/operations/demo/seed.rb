# frozen_string_literal: true

# Idempotent: running it again keeps the same rows and resets the demo passwords to the ones in Tasks::Demo::Accounts.
class Tasks::Demo::Seed < Boto::Operation
  repositories :board_repository, :column_repository, :card_repository, :account_repository, :membership_repository
  BOARD_NAME = "Demo sprint"
  # Column name => card titles, in the order the columns show.
  COLUMNS = {
    "To do" => ["Revisar o escopo do sprint", "Escrever o README"],
    "Doing" => ["Montar o quadro"],
    "Done" => ["Cadastrar as contas demo"]
  }.freeze

  def initialize(env:)
    super()
    @env = env
  end

  def call
    unless Tasks::Demo::Accounts.enabled?(@env)
      return failure(:demo_disabled, "set BOTO_DEMO=1 to seed the demo accounts")
    end

    board = board_repository.find_by(:name, BOARD_NAME) || board_repository.create(name: BOARD_NAME)
    Tasks::Demo::Accounts.all.each { |entry| join(board, upsert_account(entry)) }
    COLUMNS.each_with_index { |(name, titles), position| seed_column(board, name, position, titles) }
    board
  end

  private

  def seed_column(board, name, position, titles)
    column = column_repository.where(board_id: board.id, name:).first ||
             column_repository.create(board_id: board.id, name:, position:)
    titles.each { |title| seed_card(board, column, title) }
  end

  def seed_card(board, column, title)
    return if card_repository.exists?(board_id: board.id, title:)

    position = card_repository.count(column_id: column.id)
    card_repository.create(board_id: board.id, column_id: column.id, title:, position:)
  end

  def upsert_account(entry)
    attrs = { name: entry[:name], demo: true, password_digest: Boto::Security::Password.hash(entry[:password]) }
    account = account_repository.find_by(:email, entry[:login])
    return account_repository.update(account.id, **attrs) if account

    account_repository.create(email: entry[:login], **attrs)
  end

  def join(board, account)
    return if membership_repository.member?(board_id: board.id, account_id: account.id)

    membership_repository.create(board_id: board.id, account_id: account.id)
  end
end
