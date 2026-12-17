# frozen_string_literal: true

module Boto
  class Repository
    # Write methods, included into every repository. Fields are checked against the entity, and id and the
    # timestamps are managed here, so a caller can never set them.
    module Writing
      MANAGED_FIELDS = %i[id created_at updated_at].freeze
      TRANSACTION_OPTIONS = %i[isolation savepoint].freeze
      TEST_TRANSACTION_NESTED = "test_transaction cannot run inside another transaction: " \
                                "it would hide the outer one from publish"

      def create(**attrs)
        return create_model(attrs) if mapper.model?

        names, values = writable_columns(attrs)
        stamp(names, values, statements.insert_stamps)
        id = translate_violations { statements.insert(names).call(database, values) }
        find!(id)
      end

      # Returns the entity after the write, so a missing id shows up as nil with no extra query.
      def update(id, **attrs)
        require_id!
        return update_model(id, attrs) if mapper.model?

        names, values = writable_columns(attrs)
        return find(id) if names.empty?

        stamp(names, values, statements.update_stamps)
        run_update(names, values, id)
      end

      def delete(id)
        require_id!
        translate_violations { statements.delete.call(database, [id]) }.positive?
      end

      # Needs a filter: an empty one would delete the whole table. Returns the number of rows deleted.
      def delete_where(**filters)
        raise ArgumentError, "delete_where needs at least one filter" if filters.empty?

        translate_violations { filtered(filters).delete }
      end

      # Repository calls inside the block share its connection, which the pool keeps per fiber.
      # Only isolation: and savepoint: reach the pool. To isolate a test, use test_transaction.
      # The flag makes Boto.concurrently refuse to run inside the block: its fibers would use other connections.
      # The previous value is restored, so a nested transaction keeps the flag until the outer one ends.
      def transaction(**options, &)
        refuse_unknown_transaction_options!(options)
        options = options.except(:isolation) if in_test_transaction?
        mark_fiber(true) { database.transaction(**options, &) }
      end

      # For tests; always rolls back. publish after a commit works inside it, concurrently still refuses.
      def test_transaction(&)
        refuse_nested_test_transaction!
        mark_fiber(Boto::Concurrency::TEST_TRANSACTION) { database.transaction(rollback: :always, &) }
      end

      # Hooks of the transaction open on this repository's connection; see Boto::Orm::Transaction.
      def after_commit(&) = database.after_commit(&)

      def after_rollback(&) = database.after_rollback(&)

      private

      def refuse_unknown_transaction_options!(options)
        unknown = options.keys - TRANSACTION_OPTIONS
        return if unknown.empty?

        raise ArgumentError, "transaction takes isolation: and savepoint:, got #{unknown.join(', ')}"
      end

      # Inside test_transaction the code's transaction is nested, and only the outermost one can set the isolation;
      # the test runs one connection at a time, so dropping it there changes nothing the test can see.
      def in_test_transaction?
        Fiber[Boto::Concurrency::TRANSACTION_KEY] == Boto::Concurrency::TEST_TRANSACTION
      end

      # Checked before mark_fiber: raising inside it would restore a nil mark over the outer one.
      def refuse_nested_test_transaction!
        raise ArgumentError, TEST_TRANSACTION_NESTED if Fiber[Boto::Concurrency::TRANSACTION_KEY]
      end

      def mark_fiber(mark)
        previous = Fiber[Boto::Concurrency::TRANSACTION_KEY]
        Fiber[Boto::Concurrency::TRANSACTION_KEY] = mark
        yield
      ensure
        Fiber[Boto::Concurrency::TRANSACTION_KEY] = previous
      end

      # The column names (validated, Symbols) and their values, in the same order: the shape of the statement.
      def writable_columns(attrs)
        [attrs.keys.map { writable_member(it) }, attrs.values]
      end

      def writable_member(key)
        member = mapper.member(key)
        refuse_managed(member)
        member
      end

      # The entity after the UPDATE, or nil when the id does not exist. PostgreSQL returns the row with the UPDATE, so
      # the row is read in one statement; the other dialects read it back with a find.
      def run_update(names, values, id)
        return update_and_find(names, values, id) unless statements.returning?

        row = nil
        translate_violations { statements.update_returning(names).each(database, [*values, id]) { row = it } }
        row && reader.entity(row, nil)
      end

      def update_and_find(names, values, id)
        translate_violations { statements.update(names).call(database, [*values, id]) }
        find(id)
      end

      def refuse_managed(member)
        return unless MANAGED_FIELDS.include?(member)

        raise ArgumentError, %(field "#{member}" is managed by the repository)
      end

      # Appends the timestamps the statement writes, with one clock read, so both carry the same instant.
      def stamp(names, values, fields)
        now = clock.call.getutc
        fields.each do |field|
          names << field
          values << now
        end
      end

      # Only the timestamps the entity declares, so the repository never writes a column the entity lacks.
      # UTC, so the stored times do not depend on the machine's zone.
      def timestamps_for(*fields)
        now = clock.call.getutc
        fields.select { mapper.members.include?(it) }.to_h { [it, now] }
      end

      def translate_violations(&) = Violations.translate(mapper.entity, &)
    end
  end
end
