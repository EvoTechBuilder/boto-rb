# frozen_string_literal: true

module Boto
  module Orm
    # A foreign key as the database reports it. on_delete is a Symbol, or nil for NO ACTION.
    ForeignKey = Data.define(:column, :table, :target_column, :on_delete)
  end
end
