# frozen_string_literal: true

module Boto
  module Jobs
    # Runs what the panel asks for a failed job: retry it or delete it. The panel is not trusted, so each item is
    # checked again here, and only a job that is failed moves (the queue checks it in the same statement). Without
    # panel_actions nothing is checked or touched.
    class PanelActions
      MAX_ITEMS = 20
      MAX_ID = (2**63) - 1
      MAX_USER = 64
      ACTIONS = %w[retry delete].freeze
      DONE_OUTCOMES = { "retry" => "retried", "delete" => "deleted" }.freeze
      Action = Struct.new(:id, :job_id, :action, :user)
      LOG = "[boto] jobs: job %<job>d %<outcome>s by %<user>s (panel)"

      # queue: a lambda that gives the queue of the project; read at each action, as the pool may change at a restart.
      def initialize(queue:, batch_jobs: [], enabled: false, output: $stderr)
        @queue = queue
        @batch_jobs = batch_jobs
        @enabled = enabled
        @output = output
      end

      # The result of each valid item, as the panel reads it: { "id", "status" }. An item that is not valid is skipped.
      def call(items)
        return [] unless @enabled && items.is_a?(Array)

        items.first(MAX_ITEMS).filter_map { |item| perform(item) }
      end

      private

      def perform(item)
        action = parse(item)
        return unless action

        { "id" => action.id, "status" => execute(action) }
      end

      def parse(item)
        return unless item.is_a?(Hash)

        id, job_id, action, user = item.values_at("id", "job_id", "action", "user")
        return unless valid_id?(id) && valid_id?(job_id) && ACTIONS.include?(action) && user.is_a?(String)

        Action.new(id, job_id, action, clean_user(user))
      end

      def valid_id?(value) = value.is_a?(Integer) && value.positive? && value <= MAX_ID

      # No control characters or line breaks: the user goes to the log, and a line must not be forged through it.
      def clean_user(user) = user.scrub.gsub(/[[:cntrl:]]/, "")[0, MAX_USER]

      def execute(action)
        done = run(action)
        report(action, done ? DONE_OUTCOMES.fetch(action.action) : "refused")
        done ? "done" : "refused"
      rescue StandardError
        report(action, "failed")
        "failed"
      end

      def run(action)
        queue = @queue.call
        return queue.retry_failed(action.job_id) if action.action == "retry"

        queue.delete_failed(action.job_id, batch_jobs: @batch_jobs)
      end

      def report(action, outcome)
        @output.puts(format(LOG, job: action.job_id, outcome:, user: action.user))
      end
    end
  end
end
