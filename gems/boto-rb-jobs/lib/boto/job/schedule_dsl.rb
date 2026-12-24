# frozen_string_literal: true

module Boto
  class Job
    # The schedule macro of a job: when it runs, and the block that builds the params of each run.
    module ScheduleDsl
      # Exactly one of at ("HH:MM") or cron, and the block that builds the params of each run.
      ScheduleDeclaration = Data.define(:at, :cron, :params_block)

      # The schedule is declared on this class only: a subclass does not run it again.
      def schedule(at: nil, cron: nil, &params)
        raise ArgumentError, "#{self} declares schedule twice" if @schedule_declaration
        raise ArgumentError, "schedule needs exactly one of at: or cron:" unless [at, cron].one?(&:nil?)

        @schedule_declaration = ScheduleDeclaration.new(at:, cron:, params_block: params)
      end

      def schedule_declaration = @schedule_declaration

      # The params of one run at the given time. A job without a schedule block runs with no params.
      def scheduled_params(time)
        block = schedule_declaration&.params_block
        return {} unless block

        params = block.call(time)
        raise InvalidJob, "#{self} schedule block must return a Hash of params" unless params.is_a?(Hash)

        params
      end

      private

      # Without a block the run has no params to give, so the job must not require any.
      def validate_schedule!
        declaration = schedule_declaration
        return if declaration.nil? || declaration.params_block
        return unless job_params.required?

        raise InvalidJob, "#{self} is scheduled without a block, so its params must not be required"
      end
    end
  end
end
