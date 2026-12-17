# frozen_string_literal: true

module Boto
  module Orm
    # Raised for a feature the database in use does not have (RIGHT and FULL JOIN on an old SQLite), before any SQL.
    class Unsupported < Error
    end
  end
end
