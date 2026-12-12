# frozen_string_literal: true

require "zeitwerk"

# Defined before the loader: without the core gem nothing else defines Boto.
module Boto
  # The database layer of Boto, without Sequel. Does not depend on the core boto gem.
  module Orm
  end
end

loader = Zeitwerk::Loader.for_gem_extension(Boto)
# Each adapter loads its driver at the top; an app that uses one driver must not load the other.
loader.do_not_eager_load("#{__dir__}/orm/adapters")
loader.setup
