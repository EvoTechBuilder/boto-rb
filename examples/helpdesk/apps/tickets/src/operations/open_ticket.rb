# frozen_string_literal: true

# Opens a ticket with its first message in one transaction, so a ticket never exists without its message. The new
# ticket is published to the queue after the commit.
class Tickets::OpenTicket < Boto::Operation
  include Tickets::Announce

  def call
    input => {customer_id:, subject:, priority:, text:, now:}
    deadline = Tickets::Sla::Deadline.call({ priority:, opened_at: now })
    return deadline if deadline.failure?

    ticket, version = Tickets::TicketRepository.transaction do
      create_with_message(input, deadline.value)
    end
    announce_queued(ticket, version)
    ticket
  end

  private

  def create_with_message(attrs, due_at)
    ticket = Tickets::TicketRepository.create(subject: attrs[:subject], status: Tickets::Ticket::OPEN,
                                              priority: attrs[:priority], customer_id: attrs[:customer_id],
                                              opened_at: attrs[:now], due_at:)
    Tickets::MessageRepository.create(ticket_id: ticket.id, author_id: attrs[:customer_id], text: attrs[:text])
    [ticket, Tickets::ChannelVersionRepository.next_version(Tickets::Channel.queue)]
  end
end
