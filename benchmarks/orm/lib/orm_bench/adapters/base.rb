# frozen_string_literal: true

module OrmBench
  module Adapters
    # What every adapter answers. Operations take the Input#value built by Operations and return the ORM's own
    # object (a record, an Array of records, an Integer or true), so the checks read them the same way.
    class Base
      ATTRIBUTES = %i[id name email score g20 g100 g1000 created_at updated_at].freeze
      # Materialization stages, each one a superset of the previous: rows (the ORM's lowest public API for rows),
      # models (records built), attributes (records built, iterated and every attribute read).
      STAGES = %i[rows models attributes].freeze

      def initialize(url:, pool:, concurrency:)
        @url = url
        @pool = pool
        @concurrency = concurrency
      end

      def call(name, value) = public_send(name, value)

      def stage(name, group)
        case name
        when :rows then rows(group)
        when :models then where_100(group)
        when :attributes then read_attributes(where_100(group))
        end
      end

      def update(value)
        id, score = value
        update_score(id, score)
      end

      # Each record is iterated and every attribute read, so lazy casting (ActiveRecord) is paid here.
      def read_attributes(records)
        count = 0
        records.each do |record|
          ATTRIBUTES.each { record.public_send(it) }
          count += 1
        end
        count
      end

      def metadata
        { implementation: self.class::NAME, version: version, pool: @pool, concurrency: @concurrency,
          notes: notes }
      end
    end
  end
end
