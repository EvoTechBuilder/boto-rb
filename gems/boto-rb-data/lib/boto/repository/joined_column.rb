# frozen_string_literal: true

module Boto
  class Repository
    # A column of a joined repository in a values, group or aggregate query: its member, and the reader of the
    # repository it belongs to, which decodes and converts it the way that repository reads it.
    JoinedColumn = Data.define(:reader, :member)
  end
end
