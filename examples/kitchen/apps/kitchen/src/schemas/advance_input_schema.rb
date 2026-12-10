# frozen_string_literal: true

# The status the cook saw on screen: the order advances only if it still has this status.
class Kitchen::AdvanceInputSchema < Boto::Schema
  field :from, String
end
