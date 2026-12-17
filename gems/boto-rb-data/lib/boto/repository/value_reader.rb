# frozen_string_literal: true

module Boto
  class Repository
    # Decodes the columns of a values query the way all decodes them: the driver decoders per member, then the model's
    # conversion of a field the database keeps in another form (an attachment, a local time). Built once per repository.
    # A name is a member of this repository (a Symbol) or a JoinedColumn, which the reader of its repository answers.
    class ValueReader
      attr_reader :mapper

      def initialize(mapper:, decoders:)
        @mapper = mapper
        @decoders = mapper.members.zip(decoders).to_h.freeze
        @conversions = mapper.members.to_h { [it, Mapping::TypeConversion.for(mapper.type_of(it), checked: false)] }
                             .compact.freeze
      end

      def decoders_for(names) = names.map { decoder_of(it) }

      # nil (a count without a column) is not a joined column: it is looked up here, and finds nothing.
      def decoder_of(name) = joined?(name) ? name.reader.decoder_of(name.member) : @decoders[name]

      def conversion_of(name) = joined?(name) ? name.reader.conversion_of(name.member) : @conversions[name]

      def type_of(name) = joined?(name) ? name.reader.type_of(name.member) : @mapper.type_of(name)

      # A row is copied only when one of its names has a conversion: the driver's row can be frozen.
      def convert(rows, names)
        positions = names.each_index.select { conversion_of(names[it]) }
        return rows if positions.empty?

        rows.map { converted(it, names, positions) }
      end

      # The column is the adapter's own Array, so it is converted in place.
      def convert_column(values, name)
        conversion = conversion_of(name)
        return values unless conversion

        values.map! { it.nil? ? nil : conversion.call(it) }
      end

      private

      def joined?(name) = name.is_a?(JoinedColumn)

      def converted(row, names, positions)
        values = row.dup
        positions.each do |index|
          value = values[index]
          values[index] = conversion_of(names[index]).call(value) unless value.nil?
        end
        values
      end
    end
  end
end
