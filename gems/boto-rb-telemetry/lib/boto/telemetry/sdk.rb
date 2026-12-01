# frozen_string_literal: true

module Boto
  module Telemetry
    # Configures the OpenTelemetry SDK once per process. The tracer provider is global to the process,
    # so several :telemetry plugins share it; a forked worker has its own pid and configures its own.
    class Sdk
      def initialize
        @pid = nil
        @users = 0
        @configured = false
      end

      # Runs the block on the first start of the pid, and on later starts until one of them configures.
      # A block that raises is not counted, so a failed boot does not hold the shutdown back.
      def start(pid)
        reset_for(pid)
        @configured ||= yield
        @users += 1
      end

      # The last stop of the pid runs the block (the shutdown), and only if the SDK was configured.
      def stop(pid)
        return unless pid == @pid && @users.positive?

        @users -= 1
        return unless @users.zero?

        yield if @configured
        @configured = false
      end

      private

      # A forked child inherits the parent's count, but not its threads: it starts from zero.
      def reset_for(pid)
        return if pid == @pid

        @pid = pid
        @users = 0
        @configured = false
      end

      SHARED = new
    end
  end
end
