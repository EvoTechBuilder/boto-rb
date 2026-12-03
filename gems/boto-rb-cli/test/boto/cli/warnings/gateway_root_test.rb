# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::GatewayRootTest < Minitest::Test
  # Only what the warning reads: the route of each endpoint.
  Endpoint = Struct.new(:route)

  PROJECT = "gateway"
  MESSAGE = format(Boto::CLI::Warnings::GatewayRoot::MESSAGE, project: PROJECT)

  def test_endpoint_on_get_root_warns
    assert_equal [MESSAGE], warnings_for([Endpoint.new(%w[GET /])])
  end

  def test_other_routes_do_not_warn
    endpoints = [Endpoint.new(%w[GET /status]), Endpoint.new(%w[POST /])]

    assert_empty warnings_for(endpoints)
  end

  def test_no_endpoints_does_not_warn
    assert_empty warnings_for([])
  end

  private

  def warnings_for(endpoints)
    Boto::CLI::Warnings::GatewayRoot.new(project: PROJECT, endpoints: endpoints).warnings
  end
end
