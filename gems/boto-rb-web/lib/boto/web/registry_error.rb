# frozen_string_literal: true

module Boto
  module Web
    # Raised at boot when the components of a project cannot be indexed by selector.
    class RegistryError < StandardError; end
  end
end
