# frozen_string_literal: true

module Shop
  module Expired
    # A page whose action finds the login expired: the runtime goes to the login with this page as return_to.
    class Index < Boto::Endpoint
      get "/expired"
      returns EmptySchema

      def call = {}
    end
  end
end
