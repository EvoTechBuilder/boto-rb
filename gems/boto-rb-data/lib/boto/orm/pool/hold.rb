# frozen_string_literal: true

module Boto
  module Orm
    class Pool
      # What a fiber holds during a transaction: its connection, how many transaction scopes are open on it, the
      # hooks of the level open now (nil until one is registered) and the depth of test_transaction's level (nil
      # outside it), whose direct hooks run at once.
      Hold = Struct.new(:adapter, :depth, :hooks, :test_depth)
    end
  end
end
