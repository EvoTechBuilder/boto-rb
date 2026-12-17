# frozen_string_literal: true

require "boto"
require "boto/database"

module OrmBench
  module Adapters
    # boto-rb-data as a project uses it: a Boto::Model, a Boto::Repository and the Boto::Orm pool.
    class Boto < Base
      NAME = "boto-rb-data"

      # Models and repositories; the pool is registered under the top-level namespace (OrmBench), as the
      # :database plugin does for a project.
      module Bench
        class User < ::Boto::Model
          field :name, String
          field :email, String
          field :score, Integer
          field :g20, Integer
          field :g100, Integer
          field :g1000, Integer
        end

        class Write < ::Boto::Model
          field :name, String
          field :email, String
          field :score, Integer
          field :g20, Integer
          field :g100, Integer
          field :g1000, Integer
        end

        class UserRepository < ::Boto::Repository
          entity User
          table :bench_users

          # query is private: a project writes its own finders inside the repository.
          def first_in_group(group) = query.where(g100: group).order(:id).first
          def ids_in_group(group) = query.where(g100: group).values(:id)
          def score_total(group) = query.where(g1000: group).sum(:score)
        end

        class WriteRepository < ::Boto::Repository
          entity Write
          table :bench_writes
        end
      end

      ROWS_SQL = "SELECT id, name, email, score, g20, g100, g1000, created_at, updated_at " \
                 "FROM bench_users WHERE g100 = $1"

      def connect
        @database = ::Boto::Orm.connect(@url, size: @pool, checkout_timeout: ::Boto::Orm::DEFAULT_CHECKOUT_TIMEOUT)
        ::Boto::Database::Connections.register(::OrmBench, @database)
        [Bench::UserRepository, Bench::WriteRepository].each do |repository|
          repository.infer_shape!(@database)
          repository.prepare!(@database)
        end
      end

      def ping = @database.select("SELECT 1")

      def find(id) = Bench::UserRepository.find(id)
      def where_1(email) = Bench::UserRepository.where(email: email)
      def where_20(group) = Bench::UserRepository.where(g20: group)
      def where_100(group) = Bench::UserRepository.where(g100: group)
      def where_1000(group) = Bench::UserRepository.where(g1000: group)
      def first(group) = Bench::UserRepository.first_in_group(group)
      def count(group) = Bench::UserRepository.count(g1000: group)
      def create(attrs) = Bench::WriteRepository.create(**attrs)
      def update_score(id, score) = Bench::WriteRepository.update(id, score: score)
      def delete(id) = Bench::WriteRepository.delete(id)
      def values(group) = Bench::UserRepository.ids_in_group(group)
      def sum(group) = Bench::UserRepository.score_total(group)
      def insert_many(rows) = Bench::WriteRepository.insert_many(rows)
      def upsert_many(rows) = Bench::WriteRepository.upsert_many(rows, unique_by: :email, update: %i[score])
      def update_many(rows) = Bench::WriteRepository.update_many(rows)

      # Pool#select: the statement and its rows as Arrays, with the pg type maps the adapter installs.
      def rows(group) = @database.select(ROWS_SQL, [group])

      def count_queries
        count = 0
        handle = @database.instrument { |_sql, _seconds| count += 1 }
        yield
        count
      ensure
        @database.unsubscribe(handle)
      end

      def disconnect = @database&.disconnect

      def version = ::Boto::Database::VERSION

      def notes
        "Boto::Model + Boto::Repository; create builds the record and runs one INSERT; update reads the record " \
          "then runs one UPDATE; delete(id) runs one DELETE; no implicit transaction on writes."
      end
    end
  end
end
