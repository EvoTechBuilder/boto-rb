# frozen_string_literal: true

module Boto
  module Orm
    # Raised when the database cannot be reached or the connection drops.
    class ConnectionError < Error
    end
  end
end
