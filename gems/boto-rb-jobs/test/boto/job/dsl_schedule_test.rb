# frozen_string_literal: true

require "test_helper"
require_relative "../../support/jobs_project"

class DslScheduleTest < Minitest::Test
  def test_schedule_keeps_at_or_cron_and_its_block
    job = Class.new(Boto::Job) { schedule(at: "02:00") { { days: 1 } } }
    cron = Class.new(Boto::Job) { schedule(cron: "0 2 * * 1-5") { {} } }

    assert_equal "02:00", job.schedule_declaration.at
    assert_nil job.schedule_declaration.cron
    assert_equal "0 2 * * 1-5", cron.schedule_declaration.cron
  end

  def test_schedule_takes_exactly_one_of_at_and_cron
    assert_raises(ArgumentError) { Class.new(Boto::Job) { schedule(at: "02:00", cron: "0 2 * * *") { {} } } }
    assert_raises(ArgumentError) { Class.new(Boto::Job) { schedule { {} } } }
  end

  def test_a_second_schedule_in_the_same_class_is_refused
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Job) do
        schedule(at: "02:00") { {} }
        schedule(at: "03:00") { {} }
      end
    end

    assert_includes error.message, "declares schedule twice"
  end

  def test_subclasses_do_not_inherit_the_schedule
    parent = Class.new(Boto::Job) { schedule(at: "02:00") { {} } }
    child = Class.new(parent)

    assert_nil child.schedule_declaration
  end

  def test_job_without_a_schedule_has_none
    assert_nil Class.new(Boto::Job).schedule_declaration
  end

  def test_scheduled_params_come_from_the_block_with_the_time
    time = Time.utc(2026, 12, 24, 2)
    job = Class.new(Boto::Job) do
      param :day, String
      schedule(at: "02:00") { |at| { day: at.strftime("%F") } }
    end

    assert_equal({ day: "2026-12-24" }, job.scheduled_params(time))
  end

  def test_scheduled_params_are_empty_without_a_block
    job = Class.new(Boto::Job) { schedule(at: "02:00") }

    assert_equal({}, job.scheduled_params(Time.now))
  end

  def test_a_block_that_does_not_return_a_hash_is_refused
    job = Class.new(Boto::Job) { schedule(at: "02:00") { "not a hash" } }

    error = assert_raises(Boto::Job::InvalidJob) { job.scheduled_params(Time.now) }

    assert_includes error.message, "must return a Hash"
  end

  def test_a_scheduled_job_without_a_block_cannot_require_params
    job = Class.new(Boto::Job) do
      include JobsProject::Performs

      param :days, Integer
      schedule(at: "02:00")
    end

    assert_raises(Boto::Job::InvalidJob) { job.validate! }
  end

  def test_a_scheduled_job_without_a_block_may_have_optional_params
    job = Class.new(Boto::Job) do
      include JobsProject::Performs

      param :days, Integer, required: false
      schedule(at: "02:00")
    end

    job.validate!
  end
end
