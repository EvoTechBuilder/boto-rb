# frozen_string_literal: true

# Who may see a ticket: an agent sees every ticket, a customer only its own. A missing ticket is not visible, so the
# answer is the same 403 for a ticket that does not exist and one that belongs to someone else.
module Tickets::Access::Ticket
  def self.visible?(ticket, principal)
    return false unless ticket

    Tickets::Access::Role.agent?(principal) || ticket.customer_id == principal[:sub]
  end
end
