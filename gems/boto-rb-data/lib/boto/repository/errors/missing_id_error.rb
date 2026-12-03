# frozen_string_literal: true

module Boto
  class Repository
    # Raised when a row is found, changed or deleted by id, but the model declares id false.
    class MissingIdError < ArgumentError; end
  end
end
