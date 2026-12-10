# frozen_string_literal: true

# The waiting time of an order in whole minutes, as the card shows it. It runs in the browser too: the card divides the
# seconds itself, where the Integer type reaches the browser, since a helper's untyped argument cannot be divided there.
module Kitchen::Helpers::Clock
  extend Boto::Helper

  client def waiting(minutes) = "#{minutes} min"
end
