# frozen_string_literal: true

require "sequel"

module OrmBench
  module Adapters
    # Sequel::Model with its defaults (transactions on save, typecasting). The postgres adapter loads sequel_pg by
    # itself when the gem is installed (BUNDLE_WITH=sequel_pg); the metadata says whether it was.
    class Sequel < Base
      NAME = "sequel"
      CHECKOUT_TIMEOUT = 5

      # Counts the statements Sequel logs; it calls the logger's level method once per query.
      class QueryCounter
        attr_reader :count

        def initialize = @count = 0
        def info(_message) = @count += 1
        def warn(_message) = @count += 1
        def error(_message) = nil
        def debug(_message) = nil
      end

      def connect
        ::Sequel.extension(:fiber_concurrency) if @concurrency == :fiber
        # Same as boto-rb-data and ActiveRecord: timestamps written and read as UTC.
        ::Sequel.default_timezone = :utc
        @db = ::Sequel.connect(@url, max_connections: @pool, pool_timeout: CHECKOUT_TIMEOUT, test: true)
        @user = Class.new(::Sequel::Model(@db[:bench_users]))
        @write = Class.new(::Sequel::Model(@db[:bench_writes])) { plugin :timestamps, update_on_create: true }
      end

      def ping = @db.get(1)

      def find(id) = @user[id]
      def where_1(email) = @user.where(email: email).all
      def where_20(group) = @user.where(g20: group).all
      def where_100(group) = @user.where(g100: group).all
      def where_1000(group) = @user.where(g1000: group).all
      def first(group) = @user.where(g100: group).order(:id).first
      def count(group) = @user.where(g1000: group).count
      def create(attrs) = @write.create(attrs)
      def update_score(id, score) = @write[id]&.tap { it.update(score: score) }
      # The method name is the operation name, not a predicate.
      def delete(id) = @write.where(id: id).delete == 1 # rubocop:disable Naming/PredicateMethod

      # A plain dataset: Hashes with Sequel's typecasting, no model.
      def rows(group) = @db[:bench_users].where(g100: group).all

      def count_queries
        counter = QueryCounter.new
        @db.loggers << counter
        yield
        counter.count
      ensure
        @db.loggers.delete(counter)
      end

      def disconnect = @db&.disconnect

      def version = ::Sequel::VERSION

      def notes
        sequel_pg = if Gem.loaded_specs["sequel_pg"]
                      "with sequel_pg #{Gem.loaded_specs['sequel_pg'].version}"
                    else
                      "without sequel_pg"
                    end
        "Sequel::Model, #{sequel_pg}; create and update save inside a transaction (Sequel default); " \
          "update loads the record first; delete is Dataset#delete by id (no model load); rows is a naked dataset."
      end
    end
  end
end
