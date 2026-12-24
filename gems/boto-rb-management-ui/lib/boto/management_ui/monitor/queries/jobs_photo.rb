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

          def initialize(snapshot:, slots:, cutoff:)
            @snapshot = snapshot
            @slots = slots
            @cutoff = cutoff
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
                    .merge("schedules" => listed(photo.fetch("schedules", [])))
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
