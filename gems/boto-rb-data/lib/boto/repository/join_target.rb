# frozen_string_literal: true

module Boto
  class Repository
    # What a query needs from a joined repository: its table, the mapper that checks its members, and the value reader
    # that decodes its columns. Built by Repository.join_target when the join is made.
    JoinTarget = Data.define(:table, :mapper, :reader) do
      def member(name) = mapper.member(name)
    end
  end
end
