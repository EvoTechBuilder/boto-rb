# frozen_string_literal: true

# Fixture: a view whose own refresh replaces the mount on a refresh.
class DispatchFresh < Boto::View
  get "/fresh"

  state :loaded, Boto::Boolean, default: false
  state :refreshed, Boto::Boolean, default: false

  def mount
    self.loaded = true
  end

  def refresh
    self.refreshed = true
  end
end
