# frozen_string_literal: true

module Shop
  module SignOut
    # The target of the layout's form: a POST that the :csrf plugin must let through with the form's token.
    class Index < Boto::Endpoint
      post "/sign_out"
      returns EmptySchema

      def call = {}
    end
  end
end
