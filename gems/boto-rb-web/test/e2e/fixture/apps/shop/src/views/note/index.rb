# frozen_string_literal: true

module Shop
  module Views
    module Note
      # The note is a state of the page: the card's content reads it, and the page changes it.
      class Index < Boto::View
        state :note, String, default: "Pedido 42"

        action def rename
          self.note = "Pedido 43"
        end
      end
    end
  end
end
