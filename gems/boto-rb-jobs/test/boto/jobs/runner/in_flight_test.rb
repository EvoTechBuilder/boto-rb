# frozen_string_literal: true

require "test_helper"

class InFlightTest < Minitest::Test
  Job = Data.define(:id, :owner, :queue)

  def setup
    @in_flight = Boto::Jobs::Runner::InFlight.new
    @first = Job.new(id: 1, owner: "a", queue: "default")
    @again = @first.with(owner: "b")
    @tasks = [Object.new, Object.new]
    @in_flight.add(@first, @tasks[0])
    @in_flight.add(@again, @tasks[1])
  end

  def test_a_job_claimed_again_before_its_first_task_left_keeps_its_own_slot
    @in_flight.remove(@tasks[0])

    assert_equal [@again], @in_flight.records
    assert_equal 1, @in_flight.count("default")
    @in_flight.remove(@tasks[1])
    assert_equal 0, @in_flight.count("default")
  end

  def test_a_lost_record_matches_only_the_claim_it_came_from
    assert_equal [@tasks[0]], @in_flight.entries_for([@first]).map(&:task)
  end
end
