# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The queue photo of the jobs as the panel shows it: the queues (what waits in the photo, the slots of the live
        # processes) and the photo's sections. A photo older than the live rule, or missing, is stale: the panel says
        # so instead of showing it as current.
        class JobsPhoto
          SECTIONS = %w[running scheduled failed batches].freeze
          EMPTY_SECTION = { "total" => 0, "items" => [] }.freeze
          NO_WAITING = { "waiting" => nil, "oldest_seconds" => nil }.freeze
          NO_SLOTS = { "slots" => 0, "busy" => 0 }.freeze

          # actions: the newest panel request of each failed job id, as the store gives it.
          def initialize(snapshot:, slots:, cutoff:, actions: {})
            @snapshot = snapshot
            @slots = slots
            @cutoff = cutoff
            @actions = actions
          end

          def call
            { "snapshot_at" => Queries.iso(@snapshot&.fetch("at", nil)), "stale" => stale?, "queues" => queues }
              .merge(sections)
          end

          private

          def stale?
            @snapshot.nil? || @snapshot["at"] < @cutoff
          end

          def sections
            photo = @snapshot || {}
            SECTIONS.to_h { |name| [name, photo.fetch(name, EMPTY_SECTION)] }
                    .merge("failed" => failed(photo.fetch("failed", EMPTY_SECTION)),
                           "schedules" => listed(photo.fetch("schedules", [])))
          end

          # A failed job shows the request made for it only when the request came after the failure.
          def failed(section)
            section.merge("items" => section.fetch("items", []).map { |item| item.merge("action" => action_of(item)) })
          end

          def action_of(item)
            row = @actions[item["id"]]
            return nil unless row && row["created_at"] > Time.iso8601(item["finished_at"])

            row.slice("action", "status")
          end

          def listed(items) = { "total" => items.size, "items" => items }

          # Every queue of the photo or of a live process, by name: one that exists in only one of them still shows.
          def queues
            waiting = (@snapshot&.fetch("queues", []) || []).to_h { |row| [row["queue"], row] }
            live = @slots.to_h { |row| [row["queue"], row] }
            (waiting.keys | live.keys).sort.map { |name| queue_row(name, waiting[name], live[name]) }
          end

          def queue_row(name, waiting, live)
            { "queue" => name }.merge(waiting ? waiting.slice("waiting", "oldest_seconds") : NO_WAITING)
                               .merge(live ? live.slice("slots", "busy") : NO_SLOTS)
          end
        end
      end
    end
  end
end
