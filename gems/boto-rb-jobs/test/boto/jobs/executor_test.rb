# frozen_string_literal: true

require "test_helper"
require "stringio"
require_relative "../../support/queue_fixtures"

# Job classes for the executor tests. Each one runs ExecutorTestJobs.run_hook, which the test sets per case.
module ExecutorTestJobs
  class TestError < StandardError; end

  # Exception on purpose: Async::Stop and Interrupt are Exceptions too, and the executor must let them through.
  class Stop < Exception; end # rubocop:disable Lint/InheritException
  ZERO_CLOCK = -> { 0.0 }

  class << self
    attr_reader :calls
    attr_accessor :hook

    def reset
      @calls = 0
      @hook = -> {}
    end

    def run_hook
      @calls += 1
      hook.call
    end
  end

  reset

  class Hooked < Boto::Job
    retry_on TestError, attempts: 3, wait: 1

    def perform(**) = ExecutorTestJobs.run_hook
  end

  class Plain < Boto::Job
    def perform(**) = ExecutorTestJobs.run_hook
  end

  class Discarding < Boto::Job
    discard_on TestError

    def perform(**) = ExecutorTestJobs.run_hook
  end

  class DiscardingCode < Boto::Job
    discard_on :card_declined

    def perform(**) = ExecutorTestJobs.run_hook
  end

  class Typed < Boto::Job
    param :card, String
    retry_on StandardError, attempts: 5

    def perform(**) = ExecutorTestJobs.run_hook
  end

  class Bare < Boto::Job
    retry_on StandardError, attempts: 5
  end

  HOOKED = "ExecutorTestJobs::Hooked"
  PLAIN = "ExecutorTestJobs::Plain"
  DISCARDING = "ExecutorTestJobs::Discarding"
  DISCARDING_CODE = "ExecutorTestJobs::DiscardingCode"
  TYPED = "ExecutorTestJobs::Typed"
  BARE = "ExecutorTestJobs::Bare"
  MISSING = "ExecutorTestJobs::Missing"
end

# A queue that refuses every write: the database is down, or it answers with the given error.
class FakeQueue
  attr_reader :calls

  def initialize(raise_with: nil)
    @calls = []
    @raise_with = raise_with
  end

  def complete(_record) = record_call(:complete)

  def retry_later(_record, **) = record_call(:retry_later)

  def discard(_record, **) = record_call(:discard)

  def fail(_record, **) = record_call(:fail)

  private

  # The writes answer true: the fake plays a queue whose owner check always holds.
  def record_call(name) # rubocop:disable Naming/PredicateMethod
    @calls << name
    raise @raise_with if @raise_with

    true
  end
end

class ExecutorFakeQueueTest < Minitest::Test
  class DatabaseDown < StandardError; end

  def setup
    super
    ExecutorTestJobs.reset
    @output = StringIO.new
  end

  def test_a_write_error_at_the_end_of_a_failed_job_leaves_the_call_and_is_not_retried
    queue = FakeQueue.new(raise_with: DatabaseDown)
    ExecutorTestJobs.hook = -> { raise ExecutorTestJobs::TestError, "boom" }

    assert_raises(DatabaseDown) { executor(queue:).call(fake_record(job: ExecutorTestJobs::HOOKED)) }
    assert_equal [:retry_later], queue.calls
    assert_equal 1, ExecutorTestJobs.calls
  end

  def test_a_write_error_at_the_end_of_a_completed_job_leaves_the_call
    queue = FakeQueue.new(raise_with: DatabaseDown)

    assert_raises(DatabaseDown) { executor(queue:).call(fake_record(job: ExecutorTestJobs::PLAIN)) }
    assert_equal [:complete], queue.calls
  end

  def test_the_duration_comes_from_the_injected_clock
    times = [1.0, 3.5]
    queue = FakeQueue.new
    ExecutorTestJobs.hook = -> { raise ExecutorTestJobs::TestError, "boom" }

    outcome = executor(queue:, clock: -> { times.shift }).call(fake_record(job: ExecutorTestJobs::PLAIN))

    assert_in_delta 2.5, outcome.duration
    assert_includes @output.string, "failed after 2.50s: ExecutorTestJobs::TestError"
  end

  private

  def executor(queue:, clock: ExecutorTestJobs::ZERO_CLOCK)
    Boto::Jobs::Executor.new(queue:, registry: Boto::Jobs::Registry.new(ExecutorTestJobs), output: @output, clock:)
  end

  def fake_record(job:, params: "{}", attempts: 1)
    Boto::Jobs::Record.new(id: 7, job:, queue: "default", priority: 0, params:, attempts:, deaths: 0, again: false,
                           run_at: 0, scheduled_for: nil, instance_id: nil, owner: "worker")
  end
end

# The executor's cases, run on SQLite and on PostgreSQL. The including class supplies database_url.
module ExecutorTests
  def setup
    super
    ExecutorTestJobs.reset
    @output = StringIO.new
  end

  def test_a_completed_job_is_completed_and_writes_no_line
    id = enqueue_job(ExecutorTestJobs::HOOKED)

    assert_equal :completed, executor.call(claim_one(ExecutorTestJobs::HOOKED)).status
    assert_equal "completed", row(id)["status"]
    assert_empty @output.string
  end

  def test_a_failed_result_becomes_an_error_with_its_code
    id = enqueue_job(ExecutorTestJobs::PLAIN)
    ExecutorTestJobs.hook = -> { Boto::Operation::Result.failure(:card_declined, "card declined") }

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::PLAIN)).status
    assert_equal ["Boto::Job::Failed", "card_declined"], row(id).values_at("error_class", "error_code")
  end

  def test_retry_on_runs_the_job_attempts_times_with_the_waits_between_them
    id = enqueue_job(ExecutorTestJobs::HOOKED)
    fail_with_test_error

    assert_equal :retried, executor.call(claim_one(ExecutorTestJobs::HOOKED)).status
    assert_equal QueueFixtures::START + 1, row(id)["run_at"]
    assert_includes @output.string, "retrying in 1s (attempt 1)"
    @clock.advance(1)

    assert_equal :retried, executor.call(claim_one(ExecutorTestJobs::HOOKED)).status
    assert_equal QueueFixtures::START + 3, row(id)["run_at"]
    @clock.advance(2)

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::HOOKED)).status
    assert_equal ["failed", 3], row(id).values_at("status", "attempts")
    assert_equal 3, ExecutorTestJobs.calls
  end

  def test_discard_on_a_class_discards_without_a_retry
    id = enqueue_job(ExecutorTestJobs::DISCARDING)
    fail_with_test_error

    assert_equal :discarded, executor.call(claim_one(ExecutorTestJobs::DISCARDING)).status
    assert_equal %w[discarded ExecutorTestJobs::TestError], row(id).values_at("status", "error_class")
    assert_includes @output.string, "#{ExecutorTestJobs::DISCARDING} #{id} discarded"
  end

  def test_discard_on_a_code_discards_a_failed_result
    id = enqueue_job(ExecutorTestJobs::DISCARDING_CODE)
    ExecutorTestJobs.hook = -> { Boto::Operation::Result.failure(:card_declined, "card declined") }

    assert_equal :discarded, executor.call(claim_one(ExecutorTestJobs::DISCARDING_CODE)).status
    assert_equal "discarded", row(id)["status"]
  end

  def test_without_a_rule_the_first_error_fails_the_job
    id = enqueue_job(ExecutorTestJobs::PLAIN)
    fail_with_test_error

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::PLAIN)).status
    assert_equal "failed", row(id)["status"]
    assert_equal 1, ExecutorTestJobs.calls
  end

  def test_params_that_no_longer_fit_fail_at_once_even_with_a_retry_rule
    id = enqueue_job(ExecutorTestJobs::TYPED, "{}")

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::TYPED)).status
    assert_equal %w[failed Boto::Job::InvalidParams], row(id).values_at("status", "error_class")
    assert_equal 0, ExecutorTestJobs.calls
  end

  def test_params_that_are_not_json_fail_at_once_even_with_a_retry_rule
    id = enqueue_job(ExecutorTestJobs::TYPED, "{")

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::TYPED)).status
    assert_equal %w[failed JSON::ParserError], row(id).values_at("status", "error_class")
    assert_equal 0, ExecutorTestJobs.calls
  end

  def test_a_class_the_code_no_longer_defines_fails_the_job
    id = enqueue_job(ExecutorTestJobs::MISSING)

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::MISSING)).status
    assert_equal %w[failed Boto::Jobs::UnknownJob], row(id).values_at("status", "error_class")
  end

  def test_an_endless_recursion_is_an_error_of_the_job
    id = enqueue_job(ExecutorTestJobs::PLAIN)
    ExecutorTestJobs.hook = -> { raise SystemStackError }

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::PLAIN)).status
    assert_equal %w[failed SystemStackError], row(id).values_at("status", "error_class")
  end

  def test_a_job_without_perform_fails
    id = enqueue_job(ExecutorTestJobs::BARE)

    assert_equal :failed, executor.call(claim_one(ExecutorTestJobs::BARE)).status
    assert_equal %w[failed NotImplementedError], row(id).values_at("status", "error_class")
  end

  def test_an_exception_outside_standard_error_leaves_the_job_running
    id = enqueue_job(ExecutorTestJobs::HOOKED)
    ExecutorTestJobs.hook = -> { raise ExecutorTestJobs::Stop }

    assert_raises(ExecutorTestJobs::Stop) { executor.call(claim_one(ExecutorTestJobs::HOOKED)) }
    assert_equal "running", row(id)["status"]
    assert_empty @output.string
  end

  def test_a_job_taken_over_during_perform_is_lost_and_its_row_is_not_changed
    id = enqueue_job(ExecutorTestJobs::PLAIN)
    ExecutorTestJobs.hook = -> { steal(id) }

    assert_equal :lost, executor.call(claim_one(ExecutorTestJobs::PLAIN)).status
    assert_equal %w[running someone-else], row(id).values_at("status", "owner")
    assert_includes @output.string, "lost: another process took it over"
  end

  def test_a_job_taken_over_during_a_failing_perform_is_lost
    id = enqueue_job(ExecutorTestJobs::HOOKED)
    ExecutorTestJobs.hook = lambda do
      steal(id)
      raise ExecutorTestJobs::TestError, "boom"
    end

    assert_equal :lost, executor.call(claim_one(ExecutorTestJobs::HOOKED)).status
    assert_equal %w[running someone-else], row(id).values_at("status", "owner")
  end

  def test_the_row_and_the_output_keep_neither_the_message_nor_the_params
    id = enqueue_job(ExecutorTestJobs::TYPED, '{"card":"4111-1111"}')
    ExecutorTestJobs.hook = -> { raise ExecutorTestJobs::TestError, "card 4111-1111 declined" }

    executor.call(claim_one(ExecutorTestJobs::TYPED))

    refute_match(/4111/, row(id).values_at("error_class", "error_code", "error_location").join)
    refute_match(/4111/, @output.string)
  end

  private

  def executor
    Boto::Jobs::Executor.new(queue: @queue, registry: Boto::Jobs::Registry.new(ExecutorTestJobs),
                             output: @output, clock: ExecutorTestJobs::ZERO_CLOCK)
  end

  def enqueue_job(job, params = "{}")
    @queue.enqueue(job:, params:, queue: "default")
  end

  def claim_one(job) = claim(jobs: [job]).first

  def fail_with_test_error
    ExecutorTestJobs.hook = -> { raise ExecutorTestJobs::TestError, "card 4111 declined" }
  end

  # Another process takes the row: the owner check of every later write refuses.
  def steal(id)
    @pool.execute("UPDATE boto_jobs SET owner = #{@pool.dialect.placeholder(1)} " \
                  "WHERE id = #{@pool.dialect.placeholder(2)}", ["someone-else", id])
  end
end

class ExecutorSqliteTest < Minitest::Test
  include JobDatabases::JobDatabaseTests
  include QueueFixtures
  include ExecutorTests

  def database_url = JobsTestHelper::SQLITE_MEMORY_URL
end

class ExecutorPostgresTest < Minitest::Test
  include JobDatabases::JobDatabaseTests
  include QueueFixtures
  include ExecutorTests

  def database_url = postgres_url_or_skip
end
