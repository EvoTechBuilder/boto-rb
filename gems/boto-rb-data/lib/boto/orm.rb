# frozen_string_literal: true

module Boto
  # The database layer of Boto, without Sequel. Loaded by Boto::Database's Zeitwerk loader; it uses neither the
  # core gem nor the Repository.
  module Orm
    DEFAULT_SIZE = 5
    DEFAULT_CHECKOUT_TIMEOUT = 5

    # time_zone: the write zone, any object Time accepts as a zone (an offset String or a TZInfo timezone); nil is UTC.
    # error_output: where the errors that cannot reach a caller go (a failing after_rollback block).
    # prepared_statements: whether PostgreSQL keeps the repeated statements prepared on each connection.
    def self.connect(url, size: DEFAULT_SIZE, checkout_timeout: DEFAULT_CHECKOUT_TIMEOUT, time_zone: nil,
                     prepared_statements: true, error_output: $stderr)
      Pool.check_options!(size, checkout_timeout, prepared_statements)
      target = Url.parse(url)
      # Each connection to an in-memory SQLite is a database of its own: one connection is the only way to share it.
      Pool.new(target, size: target.memory ? 1 : size, checkout_timeout: checkout_timeout, time_zone: time_zone,
                       prepared_statements: prepared_statements, error_output: error_output)
    end
  end
end
