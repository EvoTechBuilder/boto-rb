# frozen_string_literal: true

module Boto
  # The database layer of Boto, without Sequel. Loaded by Boto::Database's Zeitwerk loader; it uses neither the
  # core gem nor the Repository.
  module Orm
    DEFAULT_SIZE = 5
    DEFAULT_CHECKOUT_TIMEOUT = 5

    # time_zone: the write zone, any object Time accepts as a zone (an offset String or a TZInfo timezone); nil is UTC.
    def self.connect(url, size: DEFAULT_SIZE, checkout_timeout: DEFAULT_CHECKOUT_TIMEOUT, time_zone: nil)
      Pool.check_options!(size, checkout_timeout)
      target = Url.parse(url)
      # Each connection to an in-memory SQLite is a database of its own: one connection is the only way to share it.
      Pool.new(target, size: target.memory ? 1 : size, checkout_timeout: checkout_timeout, time_zone: time_zone)
    end
  end
end
