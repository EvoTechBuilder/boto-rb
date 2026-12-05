# frozen_string_literal: true

# Fixture: events of the browser, an assignment from the event's value and an action that takes the event whole.
class WriterEvents < Boto::Component
  state :query, String, required: false

  arg :query, String
  action def search(query:); end
  action def clear; end
end
