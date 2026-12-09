# frozen_string_literal: true

module Shop
  module Views
    module Badges
      # The view's label is an input of the child badge: a change in the view re-renders the child.
      class Index < Boto::View
        state :label, String, default: "Novo"

        arg :name, String
        action def rename(name:)
          self.label = name
        end
      end
    end
  end
end
