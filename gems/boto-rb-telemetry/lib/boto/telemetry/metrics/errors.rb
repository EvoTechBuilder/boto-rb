# frozen_string_literal: true

require "time"

module Boto
  module Telemetry
    module Metrics
      # Groups the errors of a batch by class and origin line, so a repeated failure is one entry with a count.
      class Errors
        DEFAULT_LIMIT = 50
        MAX_MESSAGE = 500
        MAX_BACKTRACE = 30
        LOCATION_SUFFIX = /:in .*\z/

        attr_reader :dropped

        def initialize(project_dir:, clock:, limit: DEFAULT_LIMIT)
          @project_prefix = File.join(File.expand_path(project_dir), "")
          @clock = clock
          @limit = limit
          @groups = {}
          @dropped = 0
          # Requests record from the reactor while the sender thread drains; errors are rare, so a lock is cheap here.
          @lock = Thread::Mutex.new
        end

        def record(error, verb:, route:, trace_id: nil)
          backtrace = error.backtrace || []
          location = location_of(backtrace)
          key = "#{error.class.name}@#{location}"
          now = timestamp
          @lock.synchronize { add(key, error, location, backtrace, verb:, route:, trace_id:, now:) }
        end

        # Returns the groups in batch format and starts the next batch empty.
        def drain
          @lock.synchronize do
            groups = @groups.values
            @groups = {}
            @dropped = 0
            groups
          end
        end

        private

        def add(key, error, location, backtrace, verb:, route:, trace_id:, now:)
          group = @groups[key] || open_group(key, error, location, backtrace, verb:, route:, now:)
          return @dropped += 1 if group.nil?

          group[:count] += 1
          group[:last_at] = now
          group[:trace_id] = trace_id if trace_id
        end

        def open_group(key, error, location, backtrace, verb:, route:, now:)
          return nil if @groups.size >= @limit

          @groups[key] = {
            fingerprint: key, class: error.class.name, message: error.message.to_s[0, MAX_MESSAGE],
            location:, verb:, route:, count: 0, first_at: now, last_at: now, trace_id: nil,
            backtrace: backtrace.first(MAX_BACKTRACE).map { |line| relative(line) }
          }
        end

        def location_of(backtrace)
          line = backtrace.find { |entry| inside_project?(entry) } || backtrace.first
          line && relative(line).sub(LOCATION_SUFFIX, "")
        end

        def inside_project?(line)
          line.start_with?(@project_prefix)
        end

        def relative(line)
          inside_project?(line) ? line.delete_prefix(@project_prefix) : line
        end

        def timestamp
          @clock.call.getutc.iso8601
        end
      end
    end
  end
end
