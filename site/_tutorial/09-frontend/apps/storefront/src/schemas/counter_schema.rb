# frozen_string_literal: true

# What the home endpoint returns and the home view mounts.
class Storefront::CounterSchema < Boto::Schema
  field :count, Integer
end
