# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: skips :auth, so the view and its action answer without a token.
  class Open < Boto::Endpoint
    get "/open"
    returns PageSchema
    skip :auth

    def call = {}
  end
end
