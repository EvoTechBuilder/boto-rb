# frozen_string_literal: true

require "boto"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.setup

module Boto
  # Scalar static assets and the HTML page that loads them.
  module Scalar
  end
end
