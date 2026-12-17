# frozen_string_literal: true

module Boto
  class Repository
    # Decodes the columns of a values query the way all decodes them: the driver decoders per member, then the model's
    # conversion of a field the database keeps in another form (an attachment, a local time). Built once per repository.
    class ValueReader
      def initialize(mapper:, decoders:)
        @decoders = mapper.members.zip(decoders).to_h.freeze
        @conversions = mapper.members.to_h { [it, Mapping::TypeConversion.for(mapper.type_of(it), checked: false)] }
                             .compact.freeze
      end

      def decoders_for(names) = names.map { @decoders[it] }

      # A row is copied only when one of its names has a conversion: the driver's row can be frozen.
      def convert(rows, names)
        positions = names.each_index.select { @conversions.key?(names[it]) }
        return rows if positions.empty?

        rows.map { converted(it, names, positions) }
      end

      private

      def converted(row, names, positions)
        values = row.dup
        positions.each do |index|
          value = values[index]
          values[index] = @conversions[names[index]].call(value) unless value.nil?
        end
        values
      end
    end
  end
end
