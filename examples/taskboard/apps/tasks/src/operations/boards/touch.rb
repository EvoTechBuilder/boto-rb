# frozen_string_literal: true

# Bumps the version of a board and returns it. Call it inside the transaction of the change, so the version and the
# change commit together; the version is the id of the event published for that change.
# shortcut: two transactions that read the same version both write the next one, and a subscriber can miss a
# change; use a row lock or a database sequence when several processes write the same board.
class Tasks::Boards::Touch
  def self.call(board_id)
    version = Tasks::BoardRepository.find!(board_id).version.to_i + 1
    Tasks::BoardRepository.update(board_id, version:)
    version
  end
end
