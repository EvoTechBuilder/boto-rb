# frozen_string_literal: true

# Fixture: a component with a state in each browser store and one in a cookie, for the module's stores export.
class ModuleStoresSidebar < Boto::Component
  selector "module-stores-sidebar"
  state :open, Boto::Boolean, default: true, store: :local
  state :filter, String, default: "", store: :session
  state :theme, String, default: "light", store: :cookie
  state :count, Integer, default: 0
end
