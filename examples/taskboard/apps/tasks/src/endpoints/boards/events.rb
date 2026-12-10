# frozen_string_literal: true

# Subscribes before it reads the snapshot: an event published in between waits in the queue, and forward skips the
# ones at or before the snapshot's version, which the snapshot already shows.
class Tasks::Boards::Events < Boto::Endpoint
  get "/boards/:id/events"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  events status: Tasks::BoardStateSchema, card_created: Tasks::CardSchema, card_moved: Tasks::CardSchema

  def call(id:)
    updates = subscribe(Tasks::Boards::Channel.for(id))
    version, snapshot = read_state(id)

    stream(updates) do |events|
      events.emit :status, snapshot, id: version
      events.forward updates, after: version
    end
  end

  private

  # One read for both, so a change committed in between is either in the snapshot or after its version, never both.
  # SQLite reads a transaction from one snapshot; Postgres needs repeatable read for that (SQLite ignores the option).
  def read_state(id)
    Tasks::BoardRepository.transaction(isolation: :repeatable) do
      [Tasks::BoardRepository.find!(id).version.to_i, Tasks::Boards::Snapshot.call(id)]
    end
  end
end
