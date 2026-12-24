# frozen_string_literal: true

require "test_helper"

class StepTest < Minitest::Test
  def reader_class = Class.new(Boto::Job::PagingReader)
  def writer_class = Class.new(Boto::Job::ItemWriter)

  def complete_step
    read_class = reader_class
    write_class = writer_class
    Class.new(Boto::Job::Step) do
      reader read_class
      writer write_class
    end
  end

  def test_the_defaults_are_a_chunk_of_500_with_no_concurrency_and_no_skips
    step = Class.new(Boto::Job::Step)

    assert_equal 500, step.chunk_size
    assert_equal 1, step.concurrency
    assert_nil step.skip_policy
    assert_nil step.processor
  end

  def test_chunk_sets_the_size_and_the_concurrency
    step = Class.new(Boto::Job::Step) { chunk 200, concurrency: 10 }

    assert_equal 200, step.chunk_size
    assert_equal 10, step.concurrency
  end

  def test_chunk_and_concurrency_must_be_integers_of_at_least_one
    assert_raises(ArgumentError) { Class.new(Boto::Job::Step) { chunk 0 } }
    assert_raises(ArgumentError) { Class.new(Boto::Job::Step) { chunk 5, concurrency: 0 } }
    assert_raises(ArgumentError) { Class.new(Boto::Job::Step) { chunk "5" } }
  end

  def test_validate_needs_a_reader_and_a_writer
    write_class = writer_class
    read_class = reader_class
    no_reader = Class.new(Boto::Job::Step) { writer write_class }
    no_writer = Class.new(Boto::Job::Step) { reader read_class }

    assert_raises(Boto::Job::InvalidStep) { no_reader.validate! }
    assert_raises(Boto::Job::InvalidStep) { no_writer.validate! }
  end

  def test_validate_checks_the_kind_of_each_part
    read_class = reader_class
    write_class = writer_class
    wrong_reader = Class.new(Boto::Job::Step) do
      reader write_class
      writer write_class
    end
    wrong_writer = Class.new(Boto::Job::Step) do
      reader read_class
      writer read_class
    end
    wrong_processor = Class.new(Boto::Job::Step) do
      reader read_class
      writer write_class
      processor write_class
    end

    assert_raises(Boto::Job::InvalidStep) { wrong_reader.validate! }
    assert_raises(Boto::Job::InvalidStep) { wrong_writer.validate! }
    assert_raises(Boto::Job::InvalidStep) { wrong_processor.validate! }
  end

  def test_a_complete_step_is_valid_and_the_processor_is_optional
    step = complete_step

    assert_silent { step.validate! }
  end

  def test_a_processor_of_the_right_kind_is_accepted
    step = Class.new(complete_step) { processor Class.new(Boto::Job::ItemProcessor) }

    assert_silent { step.validate! }
  end

  def test_retry_on_builds_the_error_policy
    step = Class.new(Boto::Job::Step) { retry_on IOError, attempts: 4, wait: 1 }

    decision = step.error_policy.decide(IOError.new, attempt: 1)

    assert_equal :retry, decision.action
    assert_equal 1, decision.wait
    assert_equal :fail, step.error_policy.decide(IOError.new, attempt: 4).action
  end

  def test_skip_on_keeps_its_rule
    step = Class.new(Boto::Job::Step) { skip_on :missing_tax_id, limit: 10 }

    assert_equal 10, step.skip_policy.limit
    assert step.skip_policy.skippable?(Boto::Job::Failed.new(Boto::Operation::Failure.new(code: :missing_tax_id)))
  end

  def test_skip_on_takes_one_declaration_only
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Job::Step) do
        skip_on KeyError, limit: 1
        skip_on IOError, limit: 1
      end
    end

    assert_includes error.message, "one skip_on"
  end

  def test_skip_on_needs_a_target
    assert_raises(ArgumentError) { Class.new(Boto::Job::Step) { skip_on limit: 1 } }
  end

  def test_a_subclass_inherits_the_settings_of_its_parent
    parent = Class.new(complete_step) do
      chunk 300, concurrency: 4
      retry_on IOError, attempts: 2
      skip_on KeyError, limit: 3
    end
    child = Class.new(parent)

    assert_equal 300, child.chunk_size
    assert_equal 4, child.concurrency
    assert_equal parent.reader, child.reader
    assert_equal parent.writer, child.writer
    assert_equal 3, child.skip_policy.limit
    assert_equal :retry, child.error_policy.decide(IOError.new, attempt: 1).action
  end

  def test_changing_a_subclass_does_not_change_the_parent
    parent = complete_step
    child = Class.new(parent) do
      chunk 9
      writer Class.new(Boto::Job::ItemWriter)
    end

    assert_equal 500, parent.chunk_size
    refute_equal child.writer, parent.writer
  end
end
