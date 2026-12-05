# frozen_string_literal: true

module Shop
  module Views
    module Modal
      # The modal and its tabs are states of the browser: no request leaves the page for them.
      class Index < Boto::View
        get "/modal"

        state :open, Boto::Boolean, default: false
        state :tab, String, default: "a"
      end
    end
  end
end
