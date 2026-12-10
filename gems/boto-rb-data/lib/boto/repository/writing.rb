# frozen_string_literal: true

module Boto
  class Repository
    # Write methods, extended into every repository. Fields are checked against the entity, and id and the
    # timestamps are managed here, so a caller can never set them.
    module Writing
      MANAGED_FIELDS = %i[id created_at updated_at].freeze
      TEST_TRANSACTION_NESTED = "test_transaction cannot run inside another transaction: " \
                                "it would hide the outer one from publish"

      def create(**attrs)
        return create_model(attrs) if mapper.model?

        row = writable_values(attrs).merge(timestamps_for(:created_at, :updated_at))
        id = translate_violations { dataset.insert(row) }
        find!(id)
      end

      # Returns the entity after the write, so a missing id shows up as nil with no extra query.
      def update(id, **attrs)
        require_id!
        return update_model(id, attrs) if mapper.model?

        values = writable_values(attrs)
        return find(id) if values.empty?

        translate_violations { where_dataset(id: id).update(values.merge(timestamps_for(:updated_at))) }
        find(id)
      end

      def delete(id)
        require_id!
        translate_violations { where_dataset(id: id).delete }.positive?
      end

      # Needs a filter: an empty one would delete the whole table. Returns the number of rows deleted.
      def delete_where(**filters)
        raise ArgumentError, "delete_where needs at least one filter" if filters.empty?

        translate_violations { where_dataset(filters).delete }
      end

      # Repository calls inside the block share its connection, which Sequel keeps per fiber or thread.
      # Options go to Sequel. To isolate a test, use test_transaction.
      # The flag makes Boto.concurrently refuse to run inside the block: its fibers would use other connections.
      # The previous value is restored, so a nested transaction keeps the flag until the outer one ends.
      def transaction(**options, &)
        mark_fiber(true) { database.transaction(**options, &) }
      end

      # For tests; always rolls back. publish after a commit works inside it, concurrently still refuses.
      def test_transaction(&)
        refuse_nested_test_transaction!
        mark_fiber(Boto::Concurrency::TEST_TRANSACTION) { database.transaction(rollback: :always, &) }
      end

      private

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

      def writable_values(attrs)
        attrs.to_h { |key, value| [writable_member(key), value] }
      end

      def writable_member(key)
        member = mapper.member(key)
        refuse_managed(member)
        member
      end

      def refuse_managed(member)
        return unless MANAGED_FIELDS.include?(member)

        raise ArgumentError, %(field "#{member}" is managed by the repository)
      end

      # Only the timestamps the entity declares, so the repository never writes a column the entity lacks.
      # UTC, so the stored times do not depend on the machine's zone.
      def timestamps_for(*fields)
        now = clock.call.getutc
        fields.select { mapper.members.include?(_1) }.to_h { [_1, now] }
      end

      # The driver message can carry the offending value, so the error names only the entity.
      def translate_violations
        yield
      rescue Sequel::UniqueConstraintViolation
        raise UniqueViolation, "#{mapper.entity}: unique constraint violated"
      rescue Sequel::ForeignKeyConstraintViolation
        raise ForeignKeyViolation, "#{mapper.entity}: foreign key constraint violated"
      end
    end
  end
end
