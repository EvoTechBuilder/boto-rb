# frozen_string_literal: true

# What the login page mounts: the token of the form and the demo accounts (none when the demo is off).
class Kitchen::LoginPageSchema < Boto::Schema
  field :csrf_token, String
  field :demo, [Kitchen::DemoAccessSchema]
end
