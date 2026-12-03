# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"

# A project namespace with two operations: one bound to the "pedidos" project, one to "dominio".
module OperationFakes
  extend Boto::ProjectApp::Namespace

  class Charge < Boto::Operation
    def call = input.positive? ? success(input) : failure(:invalid)
  end

  class Explode < Boto::Operation
    def call = raise("boom")
  end
end

module DominioFakes
  extend Boto::ProjectApp::Namespace

  class Price < Boto::Operation
    def call = success(1)
  end
end

class OperationTracingTest < Minitest::Test
  include TelemetryTestSupport

  def setup
    OperationFakes.bind_app(Boto::ProjectContext.new(name: "pedidos", env_name: "test", env: nil))
    DominioFakes.bind_app(Boto::ProjectContext.new(name: "dominio", env_name: "test", env: nil))
    @delivery = ManualDelivery.new
    @agent = build_agent(sample: 1, delivery: @delivery)
    @agent.start
  end

  def teardown
    @agent.stop
    OperationFakes.bind_app(nil)
    DominioFakes.bind_app(nil)
  end

  def row(batch, name:, result:)
    batch[:operations].find { |op| op[:name] == name && op[:result] == result }
  end

  def test_counts_success_and_failure_by_operation_and_result
    OperationFakes::Charge.call(2)
    OperationFakes::Charge.call(-1)
    @agent.flush

    assert_equal 1, row(@delivery.last, name: "OperationFakes::Charge", result: "success")[:count]
    assert_equal 1, row(@delivery.last, name: "OperationFakes::Charge", result: "failure")[:count]
  end

  def test_an_operation_that_raises_is_counted_as_error_and_the_error_goes_on
    assert_raises(RuntimeError) { OperationFakes::Explode.call }
    @agent.flush

    assert_equal 1, row(@delivery.last, name: "OperationFakes::Explode", result: "error")[:count]
  end

  def test_an_operation_of_another_project_is_not_counted_here
    DominioFakes::Price.call
    @agent.flush

    assert_empty @delivery.last[:operations]
  end

  def test_an_operation_inside_a_sampled_request_adds_an_operation_span
    @agent.request(request_env, ->(_env) { OperationFakes::Charge.call(3) && [200, {}, []] })
    @agent.flush

    span = @delivery.last[:traces].first[:spans].find { |item| item[:kind] == "operation" }
    assert_equal "OperationFakes::Charge", span[:name]
    assert_operator span[:duration], :>=, 0
  end

  def test_an_operation_outside_a_request_records_no_span
    OperationFakes::Charge.call(1)
    @agent.flush

    assert_empty @delivery.last[:traces]
    assert_equal 1, row(@delivery.last, name: "OperationFakes::Charge", result: "success")[:count]
  end
end
