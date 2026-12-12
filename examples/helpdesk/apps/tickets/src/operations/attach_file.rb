# frozen_string_literal: true

# shortcut: only the metadata of the file is kept (name, sniffed type and size); the bytes are not stored yet, the
# storage comes with a future boto-rb-storage gem.
class Tickets::AttachFile < Boto::Operation
  repositories :ticket_repository, :attachment_repository

  def call
    input => {ticket_id:, author_id:, file:}
    ticket = ticket_repository.find(ticket_id)
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless ticket
    return failure(:closed, "ticket #{ticket_id} is closed") if ticket.status == Tickets::Ticket::CLOSED

    attachment_repository.create(ticket_id:, author_id:, filename: file.filename,
                                         content_type: file.content_type, size: file.size)
  end
end
