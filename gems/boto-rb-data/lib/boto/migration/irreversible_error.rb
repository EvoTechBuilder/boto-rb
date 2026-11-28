# frozen_string_literal: true

module Boto
  module Migration
    # Raised on rollback when a migration has no way back; nothing is undone when it is raised.
    class IrreversibleError < StandardError; end
  end
end
