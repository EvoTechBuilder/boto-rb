# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: the endpoint of a view whose template reads the param it was routed with.
  class Label < Boto::Endpoint
    get "/labels/:id"
    returns PageSchema
    param :id, Integer

    def call(**) = {}
  end
end
