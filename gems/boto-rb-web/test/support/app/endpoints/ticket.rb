# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: authorize refuses the ids of 10 and above; the params are the signed ones in actions.
  class Ticket < Boto::Endpoint
    get "/tickets/:id"
    returns PageSchema
    param :id, Integer

    authorize { |_principal, id:| id < 10 }

    def call(**) = {}
  end
end
