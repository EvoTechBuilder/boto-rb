# frozen_string_literal: true

require "test_helper"

class ComponentCallEndpointTest < Minitest::Test
  class CreateEndpoint < Boto::Endpoint
    post "/messages"
  end

  # Answers a fixed return, or raises a fixed error, and keeps the calls it got.
  class Invoker
    attr_reader :calls

    def initialize(answer = nil, error: nil)
      @answer = answer
      @error = error
      @calls = []
    end

    def call(klass, **params)
      @calls << [klass, params]
      raise @error if @error

      @answer
    end
  end

  class Composer < Boto::Component
    selector "boto-composer"
    state :sent, Integer, default: 0
  end

  def test_runs_the_endpoint_with_the_params_and_answers_its_return
    invoker = Invoker.new({ id: 3 })
    composer = Composer.build(invoker:)

    assert_equal({ id: 3 }, composer.call_endpoint(CreateEndpoint, body: "hi"))
    assert_equal [[CreateEndpoint, { body: "hi" }]], invoker.calls
  end

  def test_an_error_of_the_endpoint_becomes_an_endpoint_error_with_its_messages
    errors = [{ field: "body", message: "body is required" }]
    composer = Composer.build(invoker: Invoker.new(error: Boto::Error::Unprocessable.new(errors)))

    error = assert_raises(Boto::View::EndpointError) { composer.call_endpoint(CreateEndpoint) }

    assert_equal 422, error.status
    assert_equal ["body is required"], error.messages
  end

  def test_without_an_invoker_it_is_refused
    error = assert_raises(ArgumentError) { Composer.build.call_endpoint(CreateEndpoint) }

    assert_includes error.message, "no endpoint invoker"
  end
end
