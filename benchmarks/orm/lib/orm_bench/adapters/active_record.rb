# frozen_string_literal: true

require "active_record"

module OrmBench
  module Adapters
    # ActiveRecord with its defaults: prepared statements on PostgreSQL, callbacks, timestamps, transactions on save.
    class ActiveRecord < Base
      NAME = "activerecord"
      CHECKOUT_TIMEOUT = 5
      SCHEMA_EVENT = "SCHEMA"

      module Bench
        class User < ::ActiveRecord::Base
          self.table_name = "bench_users"
        end

        class Write < ::ActiveRecord::Base
          self.table_name = "bench_writes"
        end
      end

      def connect
        # Each fiber gets its own connection, as boto-rb-data does; with threads, the AR default.
        ActiveSupport::IsolatedExecutionState.isolation_level = :fiber if @concurrency == :fiber
        ::ActiveRecord::Base.establish_connection(url: @url, pool: @pool, checkout_timeout: CHECKOUT_TIMEOUT)
      end

      def ping = ::ActiveRecord::Base.with_connection { it.select_value("SELECT 1") }

      def find(id) = Bench::User.find_by(id: id)
      def where_1(email) = Bench::User.where(email: email).to_a
      def where_20(group) = Bench::User.where(g20: group).to_a
      def where_100(group) = Bench::User.where(g100: group).to_a
      def where_1000(group) = Bench::User.where(g1000: group).to_a
      def first(group) = Bench::User.where(g100: group).order(:id).first
      def count(group) = Bench::User.where(g1000: group).count
      def create(attrs) = Bench::Write.create!(attrs)
      def update_score(id, score) = Bench::Write.find_by(id: id)&.tap { it.update!(score: score) }
      # The method name is the operation name, not a predicate.
      def delete(id) = Bench::Write.where(id: id).delete_all == 1 # rubocop:disable Naming/PredicateMethod
      def values(group) = Bench::User.where(g100: group).pluck(:id)
      def sum(group) = Bench::User.where(g1000: group).sum(:score)
      def insert_many(rows) = Bench::Write.insert_all(rows)
      def upsert_many(rows) = Bench::Write.upsert_all(rows, unique_by: :email, update_only: %i[score])
      def update_many(rows) = Bench::Write.transaction { rows.each { update_score(it[:id], it[:score]) } }

      # pluck: Arrays with the column types cast, no model.
      def rows(group) = Bench::User.where(g100: group).pluck(*ATTRIBUTES)

      def count_queries(&)
        count = 0
        callback = ->(*, payload) { count += 1 unless payload[:name] == SCHEMA_EVENT }
        ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &)
        count
      end

      def disconnect = ::ActiveRecord::Base.connection_handler.clear_all_connections!

      def version = ::ActiveRecord.version.to_s

      def notes
        "ActiveRecord defaults (prepared statements, callbacks, no validations declared); find is find_by(id:) " \
          "(nil when missing, as the others); create and update save inside a transaction; update loads the record " \
          "first; delete is delete_all by id (no callbacks, as the others); rows is pluck of every column."
      end
    end
  end
end
