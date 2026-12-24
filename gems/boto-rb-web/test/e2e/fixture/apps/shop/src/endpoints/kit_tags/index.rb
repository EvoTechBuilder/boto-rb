# frozen_string_literal: true

module Shop
  module KitTags
    # The page writes the kit's tags with literal props, nests a card in a card and opens a native dialog.
    class Index < Boto::Endpoint
      get "/kit-tags"
      returns EmptySchema

      def call = {}
    end
  end
end
