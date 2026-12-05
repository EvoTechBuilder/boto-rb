# frozen_string_literal: true

module Shop
  module ServerBlock
    # The shipping line calls a constant, so its block is rendered on the server when count changes.
    class Index < Boto::PageEndpoint
      get "/server-block"

      state :count, Integer, default: 0
    end
  end
end
