# frozen_string_literal: true

module Shop
  module Views
    module Form
      # The fields are states of the browser; the debounced save only sends back the time it was saved.
      class Index < Boto::View
        get "/form"

        state :name, String, default: ""
        state :bio, String, default: ""
        state :saved_at, String, required: false

        action def save
          self.saved_at = Time.now.strftime("%H:%M:%S")
        end
      end
    end
  end
end
