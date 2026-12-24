# frozen_string_literal: true

require "test_helper"

class BatchPartTest < Minitest::Test
  def test_the_params_are_kept_as_a_frozen_hash_of_symbols
    tasklet = Boto::Job::Tasklet.new({ "day" => "2026-12-01", day_count: 3 })

    assert_equal({ day: "2026-12-01", day_count: 3 }, tasklet.params)
    assert_predicate tasklet.params, :frozen?
  end

  def test_a_failure_helper_returns_a_failed_result
    tasklet = Class.new(Boto::Job::Tasklet) do
      def call = failure(:missing_rate, "no rate for the day", day: 3)
    end

    result = tasklet.new({}).call

    assert_predicate result, :failure?
    assert_equal :missing_rate, result.failure.code
    assert_equal "no rate for the day", result.failure.message
    assert_equal({ day: 3 }, result.failure.details)
  end

  def test_the_batch_parts_take_the_project_app
    [Boto::Job::Tasklet, Boto::Job::ItemReader, Boto::Job::ItemProcessor, Boto::Job::ItemWriter].each do |part|
      assert_includes part.ancestors, Boto::ProjectApp, part.name
    end
  end

  def test_the_base_tasklet_call_must_be_written
    error = assert_raises(NotImplementedError) { Boto::Job::Tasklet.new({}).call }

    assert_includes error.message, "Boto::Job::Tasklet must implement call"
  end

  def test_the_base_processor_process_must_be_written
    error = assert_raises(NotImplementedError) { Boto::Job::ItemProcessor.new({}).process(1) }

    assert_includes error.message, "Boto::Job::ItemProcessor must implement process"
  end

  def test_the_base_writer_write_must_be_written
    error = assert_raises(NotImplementedError) { Boto::Job::ItemWriter.new({}).write([]) }

    assert_includes error.message, "Boto::Job::ItemWriter must implement write"
  end

  def test_the_base_reader_read_must_be_written
    error = assert_raises(NotImplementedError) { Boto::Job::ItemReader.new({}).read }

    assert_includes error.message, "Boto::Job::ItemReader must implement read"
  end

  def test_the_base_reader_does_nothing_on_open_and_close_and_has_no_checkpoint
    reader = Boto::Job::ItemReader.new({})

    assert_nil reader.open(nil)
    assert_nil reader.close
    assert_nil reader.checkpoint
  end
end
