# frozen_string_literal: true

module Boto
  module Orm
    class Pool
      # What a fiber holds during a transaction: its connection and how many transaction scopes are open on it.
      Hold = Struct.new(:adapter, :depth)
    end
  end
end
