# frozen_string_literal: true

module Boto
  class Repository
    # The shape of an upsert, checked without touching the database: the INSERT's column names and rows, the conflict
    # target and the columns the conflict updates. The keys are checked against the database before this runs.
    UpsertPlan = Data.define(:names, :values, :conflict, :update) do
      # sent: the fields the caller gave, without the ones the model fills in. The conflict updates those, minus the
      # key, plus updated_at when the table has it; created_at is never updated.
      def self.build(names:, values:, sent:, keys:, update:)
        check_keys_sent!(keys, names)
        set = update ? explicit_update(update, sent) : sent - keys
        set |= names & Statements::UPDATED_AT
        raise ArgumentError, "upsert has no column to update on conflict: pass update:" if set.empty?

        new(names: names, values: values, conflict: keys, update: set.freeze)
      end

      def self.check_keys_sent!(keys, names)
        missing = keys - names
        raise ArgumentError, "upsert: unique_by #{missing.join(', ')} is not in the row" if missing.any?
      end

      def self.explicit_update(update, sent)
        raise ArgumentError, "upsert: update: needs at least one column" if update.empty?

        names = update.map(&:to_sym)
        unknown = names - sent
        raise ArgumentError, "upsert: update: #{unknown.join(', ')} is not sent in the rows" if unknown.any?

        names
      end

      private_class_method :check_keys_sent!, :explicit_update
    end
  end
end
