# frozen_string_literal: true

module Boto
  class Repository
    # Builds entities from the rows a statement returns: Arrays in the order of the mapper's members, already decoded
    # by the statement. The includes are loaded once per call, before the first row is built.
    class RowReader
      attr_reader :mapper, :decoders, :value_reader, :aggregates

      def initialize(name:, mapper:, decoders:)
        @name = name
        @mapper = mapper
        @decoders = decoders
        @value_reader = ValueReader.new(mapper: mapper, decoders: decoders)
        @aggregates = AggregateReader.new(mapper: mapper, value_reader: @value_reader)
      end

      def columns = mapper.members

      def entities(rows, includes)
        return rows.map { build(it) } if includes.nil?

        preloaded = Including.preload(mapper, rows, includes)
        return rows.map { build(it) } if preloaded.empty?

        rows.map { build(it, Including.attach(it, preloaded)) }
      end

      def entity(row, includes)
        return build(row) if includes.nil?

        entities([row], includes).first
      end

      private

      # An invalid model names the repository and its id, so the error points at the row.
      def build(row, relations = nil)
        relations ? mapper.build(row, relations) : mapper.build(row)
      rescue Boto::Model::Invalid => e
        raise Boto::Model::Invalid.new([{ field: invalid_label(row), message: e.message }])
      end

      def invalid_label(row)
        id_index = mapper.index_of(:id)
        id_index ? "#{@name} (id #{row[id_index]})" : @name.to_s
      end
    end
  end
end
