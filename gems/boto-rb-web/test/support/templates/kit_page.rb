# frozen_string_literal: true

# Fixture: the endpoint of KitPage.
class KitPageApi < Boto::Endpoint
  get "/kit"

  def call = {}
end

# Fixture: a view that uses the components of the testkit kit, with the prefix tk.
class KitPage < Boto::View
  self.endpoint = KitPageApi

  state :name, String, default: "Ana"
end
