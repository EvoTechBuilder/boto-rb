# frozen_string_literal: true

# Fixture: an assignment that only the server can compute, so it cannot run in the browser.
class WriterServerHandler < Boto::Component
  state :label, String, required: false
end
