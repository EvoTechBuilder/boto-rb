# frozen_string_literal: true

module ShopProject
  module Components
    # Fixture: the shopper, from an endpoint of its own (no input), mounted in every page that renders it.
    class CurrentUser < Boto::Component
      selector "boto-current-user"
      source ShopProject::Me::Show
      state :me, MeSchema, required: false

      def mount(me)
        self.me = me
      end
    end
  end
end
