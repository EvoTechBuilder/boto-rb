# frozen_string_literal: true

module Shop
  module Views
    module Field
      # The page's name is the field's model: the field writes it, and the page changes it too.
      class Index < Boto::View
        state :name, String, default: "Ana"

        action def rename
          self.name = "Bia"
        end
      end
    end
  end
end
