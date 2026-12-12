# frozen_string_literal: true

module Boto
  class Repository
    # Raised when a name declared with `repository` or `repositories` is already a method of the class, a param of
    # the endpoint, or declared twice.
    class NameConflict < StandardError; end
  end
end
