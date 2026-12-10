# frozen_string_literal: true

# The waiting time of an order, counted in whole minutes. Server-side only: the browser subset has no integer division,
# so the card's block re-renders on the server when its seconds change.
module Kitchen::Helpers::Clock
  extend Boto::Helper

  def waiting(seconds) = "#{seconds / 60} min"
end
