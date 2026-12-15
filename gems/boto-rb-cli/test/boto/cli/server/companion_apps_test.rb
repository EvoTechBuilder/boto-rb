# frozen_string_literal: true

require "test_helper"

class Boto::CLI::CompanionAppsTest < Minitest::Test
  HOST = "127.0.0.1"
  RACK_APP = ->(_env) { [200, {}, []] }
  ASSIGNMENT = Boto::CLI::Server::PortPlan::Result.new(
    ports: { "catalogo" => 3000, "pedidos" => 3001 }, random: [], gateways: {}
  )
  PROJECT_APPS = { 3000 => :catalogo_app, 3001 => :pedidos_app }.freeze
  RUBY_PORTS = { "catalogo" => 3000, "pedidos" => 3001 }.freeze

  def test_serves_the_companion_on_its_default_port_with_the_run_context
    received = []
    served = call(definitions: [definition(received: received)])

    assert_equal({ management_ui: 3900 }, served.ports)
    assert_same RACK_APP, served.apps_by_port.fetch(3900)
    context = received.first
    assert_equal({ "catalogo" => :catalogo_app, "pedidos" => :pedidos_app }, context.apps)
    assert_equal({ "catalogo" => 3000, "pedidos" => 3001 }, context.ports)
    assert_equal({}, context.gateways)
    assert_equal "development", context.env_name
    assert_equal HOST, context.host
  end

  def test_the_port_variable_fixes_the_port
    served = call(definitions: [definition], env: { "BOTO_MANAGEMENT_PORT" => "4900" })

    assert_equal({ management_ui: 4900 }, served.ports)
    assert_same RACK_APP, served.apps_by_port.fetch(4900)
  end

  def test_port_zero_takes_a_free_port_that_no_other_serves
    free_ports = [3000, 4555]
    served = call(definitions: [definition], env: { "BOTO_MANAGEMENT_PORT" => "0" },
                  free_port: ->(host) { host == HOST ? free_ports.shift : raise("wrong host") })

    assert_equal({ management_ui: 4555 }, served.ports)
  end

  def test_two_companions_with_port_zero_get_different_ports
    definitions = [definition(name: :first, env: "FIRST"), definition(name: :second, env: "SECOND")]
    free_ports = [4555, 4555, 4556]
    served = call(definitions: definitions, env: { "FIRST" => "0", "SECOND" => "0" },
                  free_port: ->(_host) { free_ports.shift })

    assert_equal({ first: 4555, second: 4556 }, served.ports)
  end

  def test_a_port_already_served_by_a_project_is_an_error
    error = assert_raises(Boto::CLI::Error) do
      call(definitions: [definition], env: { "BOTO_MANAGEMENT_PORT" => "3000" })
    end

    assert_equal "companion :management_ui uses port 3000, already taken", error.message
  end

  def test_an_invalid_port_variable_is_an_error
    error = assert_raises(Boto::CLI::Error) do
      call(definitions: [definition], env: { "BOTO_MANAGEMENT_PORT" => "abc" })
    end

    assert_equal %(companion :management_ui: invalid BOTO_MANAGEMENT_PORT "abc"), error.message
  end

  def test_the_context_carries_the_frontends_configurations
    received = []
    frontends = { "painel" => :painel_configuration }
    call(definitions: [definition(received: received)], frontends: frontends)

    assert_equal frontends, received.first.frontends
  end

  def test_disabled_serves_nothing_and_builds_no_app
    built = []
    served = call(definitions: [definition(received: built)], enabled: false)

    assert_same Boto::CLI::Server::CompanionApps::NONE, served
    assert_empty built
  end

  def test_without_companions_serves_nothing
    assert_same Boto::CLI::Server::CompanionApps::NONE, call(definitions: [])
  end

  private

  def definition(name: :management_ui, env: "BOTO_MANAGEMENT_PORT", received: [])
    Boto::CLI::Companion::Definition.new(name: name, env: env, default: 3900,
                                         app_block: lambda { |context|
                                           received << context
                                           RACK_APP
                                         })
  end

  def call(definitions:, env: {}, free_port: ->(_host) { raise "no free port expected" }, enabled: true, frontends: {})
    Boto::CLI::Server::CompanionApps.new(definitions: definitions, env: env, free_port: free_port, host: HOST,
                                         enabled: enabled)
                                    .call(solution: :solution, assignment: ASSIGNMENT, ruby_ports: RUBY_PORTS,
                                          apps_by_port: PROJECT_APPS, env_name: "development", frontends: frontends)
  end
end
