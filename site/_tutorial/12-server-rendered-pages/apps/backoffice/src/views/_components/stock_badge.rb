# frozen_string_literal: true

# A badge with the stock count and an action that restocks it in the browser, with no page reload.
class Backoffice::Components::StockBadge < Boto::Component
  selector "boto-stock-badge"
  state :count, Integer

  arg :by, Integer
  action def restock(by:)
    self.count = count + by
  end
end
