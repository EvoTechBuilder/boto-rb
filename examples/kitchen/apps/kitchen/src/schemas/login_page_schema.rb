# frozen_string_literal: true

# What the login page mounts: the demo accounts (none when the demo is off).
class Kitchen::LoginPageSchema < Boto::Schema
  field :demo, [Kitchen::DemoAccessSchema]
end
