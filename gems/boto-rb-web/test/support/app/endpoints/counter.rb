# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: the endpoint of the counter view, which is protected like any endpoint.
  class Counter < Boto::Endpoint
    get "/counter"
    returns PageSchema

    def call = {}
  end
end
