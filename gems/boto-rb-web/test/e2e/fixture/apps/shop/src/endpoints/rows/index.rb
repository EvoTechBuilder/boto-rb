# frozen_string_literal: true

module Shop
  module Rows
    # Each row is a child counter: a new row is rendered by the browser, and the server mounts its child.
    class Index < Boto::Endpoint
      get "/rows"
      returns EmptySchema

      def call = {}
    end
  end
end
