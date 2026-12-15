# frozen_string_literal: true

module Boto
  module Telemetry
    module Tracing
      # Decides which requests keep a trace. `start_trace?` runs when the request starts, draws once and decides whether
      # to build spans; `keep?` runs when it ends and receives that draw (`sampled:`), so a request is sampled with the
      # probability `sample`, not `sample` squared. Errors and slow requests are kept even without the draw, but then
      # the trace has only the request span (no child spans), because those spans were never built. A request whose
      # caller sent a sampled traceparent is always traced, so the chain of services stays whole.
      class Sampler
        SERVER_ERROR = 500
        REASON_ALL = "all"
        REASON_ERROR = "error"
        REASON_SLOW = "slow"
        REASON_SAMPLE = "sample"
        REASON_PARENT = "parent"

        def initialize(sample:, slow:, all: false, random: Random)
          @sample = validate_sample(sample)
          @slow = validate_slow(slow)
          @all = all
          @random = random
        end

        def start_trace?(parent_sampled: false)
          return true if @all || parent_sampled

          sampled?
        end

        def keep?(status:, duration:, error:, sampled:, parent_sampled: false)
          return REASON_ALL if @all
          return REASON_ERROR if error || status.to_i >= SERVER_ERROR
          return REASON_SLOW if duration >= @slow
          return REASON_PARENT if parent_sampled

          REASON_SAMPLE if sampled
        end

        private

        def sampled?
          @random.rand < @sample
        end

        def validate_sample(sample)
          unless sample.is_a?(Numeric) && sample.between?(
            0, 1
          )
            raise ArgumentError,
                  "sample must be a number between 0 and 1, got #{sample.inspect}"
          end

          sample
        end

        def validate_slow(slow)
          unless slow.is_a?(Numeric) && slow.positive?
            raise ArgumentError,
                  "slow must be a positive number of seconds, got #{slow.inspect}"
          end

          slow
        end
      end
    end
  end
end
