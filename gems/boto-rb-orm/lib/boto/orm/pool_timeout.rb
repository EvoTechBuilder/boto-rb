# frozen_string_literal: true

module Boto
  module Orm
    # Raised when no connection is free within the pool's checkout_timeout.
    class PoolTimeout < Error
    end
  end
end
