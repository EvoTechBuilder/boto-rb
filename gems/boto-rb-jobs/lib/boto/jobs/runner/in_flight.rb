# frozen_string_literal: true

module Boto
  module Jobs
    class Runner
      # The jobs in progress, by task: a job that retries at once may be claimed again, with the same id, before its
      # first task has left. The loop and the heartbeat thread both read it, so each access is under
      # a Mutex; the counts per queue give the free slots without walking the entries.
      class InFlight
        Entry = Data.define(:record, :task)

        def initialize
          @mutex = Mutex.new
          @entries = {}.compare_by_identity
          @counts = Hash.new(0)
        end

        def add(record, task)
          @mutex.synchronize do
            @entries[task] = Entry.new(record, task)
            @counts[record.queue] += 1
          end
        end

        def remove(task)
          @mutex.synchronize do
            entry = @entries.delete(task)
            @counts[entry.record.queue] -= 1 if entry
          end
        end

        def count(queue) = @mutex.synchronize { @counts[queue] }

        def empty? = @mutex.synchronize { @entries.empty? }

        def entries = @mutex.synchronize { @entries.values }

        def records = @mutex.synchronize { @entries.each_value.map(&:record) }

        # Compares whole records, owner included: the same job claimed again is another entry.
        def entries_for(records) = entries.select { records.include?(it.record) }
      end
    end
  end
end
