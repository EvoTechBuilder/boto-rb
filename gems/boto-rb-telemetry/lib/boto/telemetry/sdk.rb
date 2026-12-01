# frozen_string_literal: true

module Boto
  module Telemetry
    # Configures the OpenTelemetry SDK once per process. The tracer and meter providers are global to the
    # process, so several :telemetry plugins share them; a forked worker has its own pid and configures its own.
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

      # True once a start of this pid configured the SDK (an exporter was found).
      def configured? = @configured

      # The last stop of the pid runs the block (the shutdown), and only if the SDK was configured.
      def stop(pid)
        return unless pid == @pid && @users.positive?

        @users -= 1
        return unless @users.zero?

        if @configured
          yield
          shutdown_meter_provider
        end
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

      # Drains the readers of the SDK's meter provider. Before configuration the global is a proxy, which has nothing to drain.
      def shutdown_meter_provider
        provider = OpenTelemetry.meter_provider
        provider.shutdown if provider.is_a?(OpenTelemetry::SDK::Metrics::MeterProvider)
      end

      SHARED = new
    end
  end
end
