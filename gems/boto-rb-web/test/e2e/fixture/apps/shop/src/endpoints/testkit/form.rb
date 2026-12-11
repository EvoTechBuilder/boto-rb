# frozen_string_literal: true

module Shop
  module Testkit
    # The form page of the test kit: its name field is drawn by the kit's input (as:).
    class Form < Boto::Endpoint
      get "/testkit/form"
      returns EmptySchema

      def call = {}
    end
  end
end
