# frozen_string_literal: true

require "zeitwerk"

# Defined before the loader: without the core gem nothing else defines Boto.
module Boto
  # The database layer of Boto, without Sequel. Does not depend on the core boto gem.
  module Orm
  end
end

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.setup
