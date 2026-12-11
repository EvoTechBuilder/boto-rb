# frozen_string_literal: true

module Shop
  module Note
    # The page holds a card whose content reads the page's note.
    class Index < Boto::Endpoint
      get "/note"
      returns EmptySchema

      def call = {}
    end
  end
end
