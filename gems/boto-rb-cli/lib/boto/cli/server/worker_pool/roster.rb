# frozen_string_literal: true

module Boto
  module CLI
    class Server
      class WorkerPool
        # The supervisor's bookkeeping: which process is which, when it started, the restarts waiting for their delay
        # and the quick exits in a row of each role. Only the supervisor reads or writes it.
        class Roster
          Member = Data.define(:pid, :role, :started_at)

          def initialize
            @members = {}
            @restarts = []
            @quick_exits = Hash.new(0)
          end

          def add(pid, role, started_at)
            @members[pid] = Member.new(pid:, role:, started_at:)
          end

          def remove(pid) = @members.delete(pid)

          def pids = @members.keys

          def empty? = @members.empty?

          def schedule_restart(role, at) = @restarts << [at, role]

          def clear_restarts = @restarts.clear

          # Roles whose restart is due at `now`; the others keep waiting.
          def due_restarts(now)
            due, @restarts = @restarts.partition { |at, _role| at <= now }
            due.map(&:last)
          end

          def quick_exits(role) = @quick_exits[role]

          def record_exit(role, quick:)
            @quick_exits[role] = quick ? @quick_exits[role] + 1 : 0
          end
        end
      end
    end
  end
end
