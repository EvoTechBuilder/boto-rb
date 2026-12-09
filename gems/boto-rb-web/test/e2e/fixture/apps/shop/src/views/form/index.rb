# frozen_string_literal: true

module Shop
  module Views
    module Form
      # The fields are states of the browser; the debounced save only sends back the time it was saved.
      class Index < Boto::View
        state :name, String, default: ""
        state :bio, String, default: ""
        state :saved_at, String, required: false
        state :size, Integer, default: 2
        state :sizes, [Integer], default: [1, 2, 3], readonly: true

        action def save
          self.saved_at = Time.now.strftime("%H:%M:%S")
        end
      end
    end
  end
end
