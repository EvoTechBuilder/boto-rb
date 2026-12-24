# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # The retry and delete requests by id. The rows are the ones the SQL store keeps, so both stores answer alike.
        class JobActionsTable
          def initialize
            @rows = {}
            @last_id = 0
          end

          def request(service, job_id, action, user, now:)
            live = live_open(service, job_id, now)
            return live.slice(*JobActions::VISIBLE) if live

            @last_id += 1
            row = { "id" => @last_id, "service" => service, "job_id" => job_id, "action" => action, "user" => user,
                    "status" => JobActions::PENDING, "created_at" => now }
            @rows[@last_id] = row
            row.slice(*JobActions::VISIBLE)
          end

          def take(service, now:)
            cutoff = JobActions.cutoff(now)
            rows = @rows.each_value.select do |row|
              row["service"] == service && row["status"] == JobActions::PENDING && row["created_at"] >= cutoff
            end.first(JobActions::MAX_TAKE)
            rows.each { |row| row.merge!("status" => JobActions::SENT, "sent_at" => now) }
            rows.map { |row| row.slice(*JobActions::VISIBLE) }
          end

          def complete(service, results, now:)
            results.each do |result|
              row = @rows[result["id"]]
              next unless row && row["service"] == service && row["status"] == JobActions::SENT

              row.merge!("status" => result["status"], "finished_at" => now)
            end
          end

          def open_count(service, now:)
            cutoff = JobActions.cutoff(now)
            @rows.each_value.count do |row|
              row["service"] == service && JobActions::OPEN_STATUSES.include?(row["status"]) &&
                row["created_at"] >= cutoff
            end
          end

          def latest(service, job_ids, now:)
            found = {}
            @rows.each_value do |row|
              next unless row["service"] == service && job_ids.include?(row["job_id"])

              found[row["job_id"]] = row.slice(*JobActions::VISIBLE).merge(
                "status" => JobActions.status_at(status: row["status"], created_at: row["created_at"], now:)
              )
            end
            found
          end

          def prune(cutoff)
            @rows.delete_if { |_id, row| row["created_at"] < cutoff }
          end

          private

          def live_open(service, job_id, now)
            cutoff = JobActions.cutoff(now)
            @rows.each_value.find do |row|
              row["service"] == service && row["job_id"] == job_id &&
                JobActions::OPEN_STATUSES.include?(row["status"]) && row["created_at"] >= cutoff
            end
          end
        end
      end
    end
  end
end
