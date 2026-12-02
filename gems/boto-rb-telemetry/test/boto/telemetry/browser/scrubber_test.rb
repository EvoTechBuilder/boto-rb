# frozen_string_literal: true

require "test_helper"

class ScrubberTest < Minitest::Test
  def setup
    @scrubber = Boto::Telemetry::Browser::Scrubber.new(filter: Boto::Telemetry::Filter.new)
  end

  def test_masks_emails
    assert_equal "contact [email] now", @scrubber.call("contact ana.silva+loja@mail.example.com.br now")
  end

  def test_masks_digit_runs_of_eight_or_more
    assert_equal "id [number]", @scrubber.call("id 12345678")
    assert_equal "id [number]", @scrubber.call("id 4111-1111-1111-1111")
    assert_equal "cpf [number]", @scrubber.call("cpf 123.456.789-09")
  end

  def test_keeps_digit_runs_shorter_than_eight
    assert_equal "1234567 and 1:48211 and 422", @scrubber.call("1234567 and 1:48211 and 422")
  end

  def test_masked_value_does_not_swallow_the_next_line
    assert_equal "token=[FILTERED]\nnext line", @scrubber.call("token=abc\nnext line")
  end

  def test_keeps_text_without_sensitive_data
    assert_equal "at render (app.js:10:2)", @scrubber.call("at render (app.js:10:2)")
  end

  def test_empty_text_stays_empty
    assert_equal "", @scrubber.call("")
  end
end
