# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # A DEFAULT already written as SQL, as the database reports it: a rebuild copies it back as it is.
      RawDefault = Data.define(:sql)
    end
  end
end
