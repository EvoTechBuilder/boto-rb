# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Jobs::InterruptsTest < Minitest::Test
  WAIT_STEPS = 20
  WAIT_STEP = 0.01

  def test_nothing_is_requested_before_a_signal
    assert_nil Boto::CLI::Jobs::Interrupts.new.requested
  end

  def test_a_term_signal_is_remembered_while_the_block_runs
    interrupts = Boto::CLI::Jobs::Interrupts.new

    interrupts.around do
      Process.kill("TERM", Process.pid)
      WAIT_STEPS.times do
        break if interrupts.requested

        sleep(WAIT_STEP)
      end
    end

    assert_equal :term, interrupts.requested
  end
end
