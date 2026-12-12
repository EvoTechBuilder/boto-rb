# frozen_string_literal: true

module Boto
  module Orm
    # Base of every error the database layer raises; driver messages are not carried up (they may hold values).
    class Error < StandardError
    end
  end
end
