# frozen_string_literal: true

module Shop
  module Components
    # A field with a model: the page's state and the field's value follow each other, both ways.
    class TextField < Boto::Component
      selector "boto-text-field"

      model :value, String
      prop :label, String
      prop :error, String, required: false

      action def clear
        self.value = ""
      end
    end
  end
end
