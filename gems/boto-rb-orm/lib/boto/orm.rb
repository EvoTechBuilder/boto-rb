# frozen_string_literal: true

require "zeitwerk"

# Defined before the loader: without the core gem nothing else defines Boto.
module Boto
  # The database layer of Boto, without Sequel. Does not depend on the core boto gem.
  module Orm
    DEFAULT_SIZE = 5
    DEFAULT_CHECKOUT_TIMEOUT = 5

    def self.connect(url, size: DEFAULT_SIZE, checkout_timeout: DEFAULT_CHECKOUT_TIMEOUT)
      Pool.check_options!(size, checkout_timeout)
      target = Url.parse(url)
      # Each connection to an in-memory SQLite is a database of its own: one connection is the only way to share it.
      Pool.new(target, size: target.memory ? 1 : size, checkout_timeout: checkout_timeout)
    end
  end
end

loader = Zeitwerk::Loader.for_gem_extension(Boto)
# Each adapter loads its driver at the top; an app that uses one driver must not load the other.
loader.do_not_eager_load("#{__dir__}/orm/adapters")
loader.setup
