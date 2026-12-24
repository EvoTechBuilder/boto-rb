# frozen_string_literal: true

module Boto
  module Jobs
    # Enqueues each scheduled job at its slot, once across replicas. It only decides and writes: the caller runs #tick
    # every second. The wall clock only wakes it up; the database clock decides what is due.
    class Scheduler
      # A slot later than this is lost: a run hours after its time does more harm than none.
      MAX_DELAY = 3600
      # Below any wall time, so the first tick checks every job.
      CHECK_NOW = -Float::INFINITY

      def initialize(pool:, schedules:, clock: DatabaseClock.new(pool), wall: -> { Time.now.to_i }, output: $stderr)
        @pool = pool
        @schedules = schedules
        @clock = clock
        @wall = wall
        @output = output
        @ledger = Ledger.new(pool)
        @next_at = schedules.transform_values { CHECK_NOW }
      end

      # Once, when the loop starts. A new job or expression begins at now, so it never fires a slot already past.
      def start
        now = clock.now
        schedules.each { |job, schedule| ledger.register(job.name, schedule.expression, now) }
      end

      # Enqueues the due slots and returns how many jobs it enqueued. A database error is raised after every due job had
      # its turn: a block with a broken query must not hold back the schedules of the others.
      def tick
        wall_now = wall.call
        failure = nil
        enqueued = @next_at.keys.select { |job| due?(job, wall_now) }.sum do |job|
          check(job)
        rescue Boto::Orm::Error => e
          failure ||= e
          0
        end
        failure ? raise(failure) : enqueued
      end

      private

      attr_reader :pool, :schedules, :clock, :wall, :output, :ledger

      def due?(job, wall_now)
        at = @next_at.fetch(job)
        !at.nil? && at <= wall_now
      end

      # The next check comes from the same database time as the decision: a later read could skip a slot.
      def check(job)
        now, enqueued = settle(job)
        @next_at[job] = schedules.fetch(job).next_after(Time.at(now))&.to_i
        enqueued
      end

      # A job that fails is reported and left for the next slot; a database error goes up and is retried next second.
      def settle(job)
        now = nil
        enqueued = pool.transaction do
          now = clock.now
          settle_slot(job, now)
        end
        [now, enqueued]
      rescue Boto::Orm::Error
        raise
      rescue StandardError => e
        report(job, e)
        [now, 0]
      end

      def settle_slot(job, now)
        slot = schedules.fetch(job).last_before(Time.at(now))&.to_i
        return 0 if slot.nil? || slot <= ledger.last_slot(job.name)

        fire(job, slot, now)
      end

      def fire(job, slot, now)
        enqueued = now - slot > MAX_DELAY ? lost(job, slot) : enqueue(job, slot)
        ledger.advance(job.name, slot)
        enqueued
      end

      def enqueue(job, slot)
        params = job.scheduled_params(schedules.fetch(job).zone.at(Time.at(slot)))
        id = job.enqueue_now(params, queue: job.queue, priority: Boto::Job::Enqueuing::DEFAULT_PRIORITY,
                                     wait: Boto::Job::Enqueuing::NO_WAIT, run_at: nil, scheduled_for: slot)
        id.nil? ? 0 : 1
      end

      def lost(job, slot)
        output.puts "jobs: #{job.name} schedule lost: slot #{slot} is more than #{MAX_DELAY} s late"
        0
      end

      # The class and the line only: a message or the params could carry a secret.
      def report(job, error)
        output.puts "jobs: #{job.name} schedule not enqueued (#{error.class}) at #{error.backtrace_locations&.first}"
      end
    end
  end
end
