# frozen_string_literal: true

module Shop
  module Views
    module Badges
      # The page's state is an input of the child badge: a change here re-renders the child.
      class Index < Boto::View
        get "/badges"

        state :label, String, default: "Novo"

        arg :name, String
        action def rename(name:)
          self.label = name
        end
      end
    end
  end
end
