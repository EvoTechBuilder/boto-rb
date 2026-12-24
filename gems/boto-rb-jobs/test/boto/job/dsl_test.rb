# frozen_string_literal: true

require "test_helper"

class JobDslTest < Minitest::Test
  def base_job
    Class.new(Boto::Job) do
      queue :mailers
      param :order_id, Integer
      retry_on IOError, attempts: 3
    end
  end

  def test_the_default_queue_is_default
    assert_equal :default, Class.new(Boto::Job).queue
  end

  def test_queue_sets_a_symbol_and_refuses_anything_else
    job = Class.new(Boto::Job)

    job.queue :batch

    assert_equal :batch, job.queue
    assert_raises(ArgumentError) { job.queue "batch" }
  end

  def test_a_subclass_inherits_queue_params_and_error_rules
    parent = base_job
    child = Class.new(parent)

    assert_equal :mailers, child.queue
    assert_equal [:order_id], child.job_params.names
    assert_equal 2, child.error_policy.decide(IOError.new, attempt: 2).wait
  end

  def test_declarations_in_a_subclass_do_not_change_the_parent
    parent = base_job
    child = Class.new(parent) do
      queue :batch
      param :note, String
      discard_on IOError
    end

    assert_equal :mailers, parent.queue
    assert_equal [:order_id], parent.job_params.names
    assert_equal :retry, parent.error_policy.decide(IOError.new, attempt: 1).action
    assert_equal :batch, child.queue
  end

  def test_declarations_in_the_parent_after_a_subclass_do_not_reach_it
    parent = base_job
    child = Class.new(parent)

    parent.param :late, String

    assert_equal [:order_id], child.job_params.names
  end

  def test_param_identifying_false_is_kept_out_of_the_identity
    job = Class.new(Boto::Job) do
      param :order_id, Integer
      param :requested_by, String, required: false, identifying: false
    end

    assert_equal({ order_id: 1 }, job.job_params.identifying({ order_id: 1, requested_by: "ana" }))
  end
end
