# frozen_string_literal: true

module Boto
  # Param, schema and model type for a Time in the time zone in use: the application's, or the one a `use` sets.
  # The coercion lives in Types::Coercion.local_time, which reads the zone when it runs.
  module LocalTime
  end
end
