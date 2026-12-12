# frozen_string_literal: true

module Boto
  class Repository
    # Raised at boot when a repository declared with `repository` or `repositories` does not resolve to a
    # Boto::Repository of the project.
    class UnknownRepository < StandardError; end
  end
end
