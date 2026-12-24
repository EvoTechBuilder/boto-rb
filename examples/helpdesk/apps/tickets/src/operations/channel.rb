# frozen_string_literal: true

# The pub/sub channels of the helpdesk: one per ticket (its conversation), one for its typing flags and one for the
# agents' queue.
module Tickets::Channel
  QUEUE = "queue"

  def self.ticket(ticket_id) = "ticket:#{ticket_id}"

  def self.typing(ticket_id) = "ticket:#{ticket_id}:typing"

  def self.queue = QUEUE
end
