# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # One N+1 group of a batch: a route and a normalized query, checked against the limits of the format.
        module NPlusOneEntry
          extend Checks

          def self.call(item)
            data = stringify(item, "n_plus_one").slice(*N_PLUS_ONE_KEYS)
            data.merge(
              "fingerprint" => text(data["fingerprint"], "n_plus_one fingerprint",
                                    max: MAX_N_PLUS_ONE_FINGERPRINT_LENGTH),
              "verb" => optional_text(data["verb"], "n_plus_one verb", max: MAX_VERB_LENGTH),
              "route" => optional_text(data["route"], "n_plus_one route", max: MAX_PATH_LENGTH),
              "sql" => text(data["sql"], "n_plus_one sql", max: MAX_SQL_LENGTH),
              "count" => count(data["count"], "n_plus_one count"),
              "max_repeats" => count(data["max_repeats"], "n_plus_one max_repeats"),
              "first_at" => timestamp(data["first_at"], "n_plus_one first_at"),
              "last_at" => timestamp(data["last_at"], "n_plus_one last_at"),
              "trace_id" => optional_hex(data["trace_id"], "n_plus_one trace_id", length: TRACE_ID_LENGTH)
            )
          end
        end
      end
    end
  end
end
