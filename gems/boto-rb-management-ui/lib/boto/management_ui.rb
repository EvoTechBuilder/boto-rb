# frozen_string_literal: true

require "boto"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
# Companions are loaded by `boto run` through their own path, not as constants.
loader.ignore("#{__dir__}/companions")
loader.setup

module Boto
  # Namespace of the gem; its panel and monitor are loaded from lib/boto/.
  module ManagementUi
  end
end
