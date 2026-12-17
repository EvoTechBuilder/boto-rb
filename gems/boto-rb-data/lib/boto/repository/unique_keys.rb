# frozen_string_literal: true

module Boto
  class Repository
    # The column sets an upsert can name as its conflict target: the primary key and every unique index. Built once
    # per repository from what the database reports, then frozen.
    class UniqueKeys
      def initialize(indexes, primary_key)
        sets = indexes.select(&:unique).map(&:columns) << primary_key
        @sets = sets.reject(&:empty?).map { it.sort.freeze }.uniq.freeze
        freeze
      end

      # The database matches the target by its set of columns, so the order given does not matter.
      def check!(columns, table)
        return if @sets.include?(columns.sort)

        raise UnknownUniqueIndex.new(table, columns, @sets)
      end
    end
  end
end
