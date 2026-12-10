# frozen_string_literal: true

# A request that clashes with the state of the resource, e.g. a reply on a closed ticket.
class Tickets::Errors::Conflict < Boto::Error
  STATUS = 409
end
