# frozen_string_literal: true

module Shop
  module Modal
    # The modal and its tabs are states of the browser: no request leaves the page for them.
    class Index < Boto::PageEndpoint
      get "/modal"

      state :open, Boto::Boolean, default: false
      state :tab, String, default: "a"
    end
  end
end
