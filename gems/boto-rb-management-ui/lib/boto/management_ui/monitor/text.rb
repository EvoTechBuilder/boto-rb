# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # The server gives the path as binary, and SQLite binds a binary String as a BLOB, which never equals a text
      # column: a value taken from the path becomes UTF-8 before it reaches a store.
      module Text
        def self.utf8(value) = String.new(value, encoding: Encoding::UTF_8)
      end
    end
  end
end
