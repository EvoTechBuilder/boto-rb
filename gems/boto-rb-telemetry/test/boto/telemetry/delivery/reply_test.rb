# frozen_string_literal: true

require "test_helper"
require "stringio"

class ReplyTest < Minitest::Test
  Reply = Boto::Telemetry::Delivery::Reply

  # Reads its body in chunks, the way Net::HTTP does, and records how far it was read.
  class FakeResponse
    attr_reader :chunks_read

    def initialize(code, chunks)
      @code = code
      @chunks = chunks
      @chunks_read = 0
    end

    def code = @code.to_s

    def read_body
      @chunks.each do |chunk|
        @chunks_read += 1
        yield chunk
      end
    end
  end

  def test_read_returns_the_body_of_a_2xx_reply
    assert_equal "{}", Reply.read(FakeResponse.new(200, ["{", "}"]))
  end

  def test_read_is_nil_for_a_status_outside_2xx_and_reads_nothing
    response = FakeResponse.new(500, ["{}"])

    assert_nil Reply.read(response)
    assert_equal 0, response.chunks_read
  end

  def test_read_stops_at_the_limit_and_leaves_the_rest_unread
    chunk = "x" * (Reply::MAX_BYTES / 2)
    response = FakeResponse.new(200, [chunk, chunk, chunk, chunk])

    assert_raises(Reply::TooLarge) { Reply.read(response) }
    assert_equal 3, response.chunks_read
  end

  def test_from_body_returns_the_actions_list
    body = '{"actions":[{"id":7,"action":"retry","job_id":42,"user":"ana"}]}'

    assert_equal [{ "id" => 7, "action" => "retry", "job_id" => 42, "user" => "ana" }], Reply.from_body(body)
  end

  def test_from_body_ignores_an_empty_invalid_or_foreign_body
    ["", nil, "not json", "[]", '{"actions":"x"}', '{"actions":[]}', '{"other":1}'].each do |body|
      assert_nil Reply.from_body(body), body.inspect
    end
  end

  def test_from_hash_reads_the_actions_of_a_transport_reply
    assert_equal [{ "id" => 1 }], Reply.from_hash({ "actions" => [{ "id" => 1 }] })
    assert_nil Reply.from_hash(nil)
  end

  def test_hand_over_calls_the_handler_and_says_when_it_fails
    err = StringIO.new
    seen = []
    Reply.hand_over([1], on_actions: ->(list) { seen << list }, err:)
    Reply.hand_over([2], on_actions: ->(_) { raise "boom" }, err:)

    assert_equal [[1]], seen
    assert_includes err.string, "RuntimeError"
  end

  def test_hand_over_does_nothing_without_actions_or_handler
    err = StringIO.new

    assert_nil Reply.hand_over(nil, on_actions: ->(_) { raise "never" }, err:)
    assert_empty err.string
  end
end
