# frozen_string_literal: true

# A page with one state and one action: the browser sends the click, the server changes the count.
class Storefront::Home::Index < Boto::PageEndpoint
  get "/"

  state :count, Integer, default: 0

  arg :by, Integer
  action def bump(by:)
    self.count = count + by
  end
end
