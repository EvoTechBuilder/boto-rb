# frozen_string_literal: true

require "test_helper"

class Tickets::Sla::DeadlineTest < Minitest::Test
  OPENED_AT = Time.utc(2026, 12, 9, 10, 0, 0)

  def deadline(priority) = Tickets::Sla::Deadline.call({ priority:, opened_at: OPENED_AT })

  def test_each_priority_has_its_hours_counted_from_the_opening
    assert_equal OPENED_AT + (4 * 3600), deadline("high").value
    assert_equal OPENED_AT + (24 * 3600), deadline("normal").value
    assert_equal OPENED_AT + (72 * 3600), deadline("low").value
  end

  def test_an_unknown_priority_fails
    assert_equal :unknown_priority, deadline("urgent").failure.code
  end

  def test_the_result_depends_only_on_the_given_time
    first = Tickets::Sla::Deadline.call({ priority: "high", opened_at: OPENED_AT })
    second = Tickets::Sla::Deadline.call({ priority: "high", opened_at: OPENED_AT })

    assert_equal first.value, second.value
  end
end
