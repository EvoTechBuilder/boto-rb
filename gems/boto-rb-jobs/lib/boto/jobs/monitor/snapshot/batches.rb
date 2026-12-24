# frozen_string_literal: true

module Boto
  module Jobs
    class Monitor
      class Snapshot
        # The batches: the running and failed instances first, then the newest completed ones, each with its steps read
        # in one statement. The total counts the running and failed ones only, and never less than the items: counting
        # every completed instance would walk the whole history.
        class Batches
          ORDER = {
            "running" => "ORDER BY created_at, id",
            "failed" => "ORDER BY finished_at DESC, id DESC",
            "completed" => "ORDER BY finished_at DESC, id DESC"
          }.freeze
          INSTANCE_COLUMNS = %i[id job params run status created_at finished_at].freeze
          STEP_COLUMNS = %i[instance_id run name status read_count filtered_count skipped_count written_count
                            retry_count started_at finished_at error_class].freeze

          def initialize(pool:, params:, limit:)
            @pool = pool
            @params = params
            @limit = limit
          end

          def call
            listed = items
            { total: [total, listed.size].max, items: listed }
          end

          private

          # Two equality counts, not one IN: each one takes the status index whatever share of the table it covers.
          def total
            %w[running failed].sum do |status|
              Reads.count(@pool, "FROM boto_job_instances WHERE status = #{mark(1)}", [status])
            end
          end

          def items
            instances = recent_instances
            steps = steps_by(instances)
            instances.map { item(it, steps.fetch([it[:id], it[:run]], [])) }
          end

          def recent_instances
            ORDER.keys.each_with_object([]) do |status, rows|
              room = @limit - rows.size
              rows.concat(instances(status, room)) if room.positive?
            end
          end

          def instances(status, room)
            tail = "FROM boto_job_instances WHERE status = #{mark(1)} #{ORDER.fetch(status)} LIMIT #{mark(2)}"
            Reads.rows(@pool, INSTANCE_COLUMNS, tail, [status, room])
          end

          def steps_by(instances)
            return {} if instances.empty?

            ids = instances.map { it[:id] }
            marks = Queue::Sql.marks(@pool, 1, ids.size)
            tail = "FROM boto_job_steps WHERE instance_id IN (#{marks}) ORDER BY position"
            Reads.rows(@pool, STEP_COLUMNS, tail, ids).group_by { [it[:instance_id], it[:run]] }
          end

          def item(instance, steps)
            { id: instance[:id], job: instance[:job], params: @params.call(instance[:params]),
              status: instance[:status], run: instance[:run], started_at: Reads.iso(instance[:created_at]),
              finished_at: Reads.iso(instance[:finished_at]), steps: steps.map { step_item(it) } }
          end

          def step_item(row)
            { name: row[:name], status: row[:status], read: row[:read_count], filtered: row[:filtered_count],
              skipped: row[:skipped_count], written: row[:written_count], retries: row[:retry_count],
              started_at: Reads.iso(row[:started_at]), finished_at: Reads.iso(row[:finished_at]),
              error_class: row[:error_class] }
          end

          def mark(index) = Queue::Sql.mark(@pool, index)
        end
      end
    end
  end
end
