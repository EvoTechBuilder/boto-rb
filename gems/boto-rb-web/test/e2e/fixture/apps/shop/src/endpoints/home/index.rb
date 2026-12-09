# frozen_string_literal: true

module Shop
  module Home
    # The index of the fixture: one link per case of the e2e specs.
    class Index < Boto::Endpoint
      get "/"
      returns EmptySchema

      def call = {}
    end
  end
end
