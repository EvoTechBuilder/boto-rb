# frozen_string_literal: true

module Boto
  class Repository
    # Turns the name of a join into its table, alias, ON and target, as the query builder asks. A relation name
    # (belongs_to or has_many of the model) builds the ON from its key; a repository class is the general form, whose
    # ON the caller gives; a Symbol with on: or a cross join is a plain table, with no target to check its columns.
    class Joiner
      def initialize(mapper:)
        @mapper = mapper
      end

      def call(query, kind, table, on, as)
        return repository_join(table, on, as) if repository?(table)
        return [table, as, on, nil] if on || kind == :cross

        relation_join(query, table, as)
      end

      private

      def repository?(table) = table.is_a?(Class) && table < Boto::Repository

      def repository_join(klass, on, as)
        target = klass.join_target
        [target.table, as, on, target]
      end

      # Raises for a name that is not an association of the model, as includes does.
      def relation_join(query, name, as)
        association = @mapper.associations_for([name]).first
        target = Mapping::ModelLookup.repository_for!(association.target, from: @mapper.entity).join_target
        alias_name = as || name
        local, joined = relation_keys(association)
        condition = query[local] == query[alias_name, joined]
        [target.table, alias_name, condition, target]
      end

      # belongs_to keeps its key on this table and points at the id of the joined one; has_many is the reverse.
      def relation_keys(association)
        return [association.key, :id] if association.belongs_to?

        [:id, association.key]
      end
    end
  end
end
