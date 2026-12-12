# frozen_string_literal: true

module Boto
  module Orm
    # The logical type of a db_type, classified as Sequel's schema_column_type did (plus json for jsonb, which the
    # pg_json extension adds there), so boto-rb-data's TypeCatalog keeps comparing the same symbols.
    module ColumnType
      # Ordered: the first match wins. \b stops a prefix from matching another word (interval is not int).
      RULES = [
        [:string, /\A(?:character(?: varying)?|n?(?:var)?char|n?text|string|clob)\b/],
        [:integer, /\A(?:int(?:eger)?|(?:big|small|tiny)int)\b/],
        [:date, /\Adate\z/],
        [:datetime, /\A(?:small)?datetime(?:\(\d\))?\z|\Atimestamp(?:\(\d\))?(?: with(?:out)? time zone)?\z/],
        [:time, /\Atime(?: with(?:out)? time zone)?\z/],
        [:boolean, /\Abool(?:ean)?\z/],
        [:float, /\A(?:real|float(?: unsigned)?|double(?: precision)?|double\(\d+,\d+\)(?: unsigned)?)\z/],
        [:integer, /\A(?:numeric|decimal|number)\(\d+,\s*0\)\z/],
        [:decimal, /\A(?:numeric|decimal|number)(?:\(\d+,\s*-?\d+\))?\z/],
        [:blob, /\A(?:bytea|blob|image|(?:var)?binary)\b/],
        [:json, /\Ajsonb?\z/]
      ].freeze

      def self.for(db_type)
        RULES.each { |type, pattern| return type if pattern.match?(db_type) }
        nil
      end
    end
  end
end
