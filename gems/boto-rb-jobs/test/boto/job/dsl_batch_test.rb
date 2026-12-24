# frozen_string_literal: true

require "test_helper"

class JobDslBatchTest < Minitest::Test
  def tasklet_class = Class.new(Boto::Job::Tasklet) { def call = nil }

  def step_class
    read_class = Class.new(Boto::Job::PagingReader)
    write_class = Class.new(Boto::Job::ItemWriter)
    Class.new(Boto::Job::Step) do
      reader read_class
      writer write_class
    end
  end

  def test_a_job_without_steps_is_not_a_batch
    refute_predicate Class.new(Boto::Job), :batch?
    assert_empty Class.new(Boto::Job).steps
  end

  def test_step_keeps_the_class_and_the_start_option_in_order
    first = step_class
    second = step_class
    job = Class.new(Boto::Job) do
      step first, allow_start_if_complete: true
      step second
    end

    assert_predicate job, :batch?
    assert_equal [first, second], job.steps.map(&:klass)
    assert_equal [true, false], job.steps.map(&:allow_start_if_complete)
    assert_predicate job.steps, :frozen?
  end

  def test_a_job_with_steps_and_no_perform_is_valid
    declared = step_class
    job = Class.new(Boto::Job) { step declared }

    assert_silent { job.validate! }
  end

  def test_a_tasklet_is_a_valid_step
    tasklet = tasklet_class
    job = Class.new(Boto::Job) { step tasklet }

    assert_silent { job.validate! }
  end

  def test_a_job_with_its_own_perform_and_steps_is_refused
    job = Class.new(Boto::Job) do
      step Class.new(Boto::Job::Tasklet) { def call = nil }
      def perform(**) = nil
    end

    assert_raises(Boto::Job::InvalidJob) { job.validate! }
  end

  def test_a_job_with_neither_perform_nor_steps_is_refused
    assert_raises(Boto::Job::InvalidJob) { Class.new(Boto::Job).validate! }
  end

  def test_a_job_with_a_perform_and_no_steps_is_valid
    job = Class.new(Boto::Job) { def perform(**) = nil }

    assert_silent { job.validate! }
  end

  def test_the_same_step_twice_is_refused
    shared = step_class
    job = Class.new(Boto::Job) do
      step shared
      step shared
    end

    assert_raises(Boto::Job::InvalidJob) { job.validate! }
  end

  def test_a_step_must_be_a_step_or_a_tasklet
    job = Class.new(Boto::Job) { step String }

    assert_raises(Boto::Job::InvalidJob) { job.validate! }
  end

  def test_each_step_is_validated_with_the_job
    broken = Class.new(Boto::Job::Step)
    job = Class.new(Boto::Job) { step broken }

    assert_raises(Boto::Job::InvalidStep) { job.validate! }
  end

  def test_a_subclass_inherits_the_steps_and_its_own_steps_stay_with_it
    parent_step = step_class
    parent = Class.new(Boto::Job) { step parent_step }
    child_step = step_class
    child = Class.new(parent) { step child_step }

    assert_equal [parent_step], parent.steps.map(&:klass)
    assert_equal [parent_step, child_step], child.steps.map(&:klass)
  end

  def test_perform_now_refuses_a_batch_and_points_to_the_queue
    declared = step_class
    job = Class.new(Boto::Job) { step declared }

    error = assert_raises(Boto::Jobs::Error) { job.perform_now }

    assert_includes error.message, "runs by steps"
  end
end
