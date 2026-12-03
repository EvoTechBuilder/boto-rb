# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunGatewayTest < Minitest::Test
  include RunCommandHelpers

  def test_gateway_serves_its_services_on_their_ports_and_a_free_one
    with_gateway_solution do |dir|
      assert_equal 0, run_command(%w[--no-reload], cwd: dir, free_port: free_ports(6001))

      gateway = @server.apps_by_port.fetch(3000)
      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
      assert_equal 3000, gateway.port
      assert_equal({ CATALOG => 4101, USERS => 6001 }, gateway.services.transform_values(&:port))
      assert_same @server.apps_by_port.fetch(4101), gateway.services.fetch(CATALOG)
    end
  end

  def test_running_a_gateway_runs_its_services_too
    with_gateway_solution do |dir|
      assert_equal 0, run_command([GATEWAY], cwd: dir, free_port: free_ports(6001))

      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
    end
  end

  def test_running_a_service_runs_only_it_on_the_base_port
    with_gateway_solution do |dir|
      assert_equal 0, run_command([USERS], cwd: dir)

      assert_equal [3000], @server.apps_by_port.keys
    end
  end

  def test_reload_serves_the_services_on_their_ports
    with_gateway_solution do |dir|
      assert_equal 0, run_command([], cwd: dir, free_port: free_ports(6001))

      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
      health = Rack::MockRequest.new(@server.apps_by_port.fetch(4101)).get("/health/live")
      assert_equal 200, health.status
    end
  end

  def test_gateway_announces_its_services_and_the_panel
    out = StringIO.new
    lines = [
      "Gateway #{GATEWAY} on http://127.0.0.1:3000",
      "  #{CATALOG}  http://127.0.0.1:3000/#{CATALOG}   http://127.0.0.1:4101",
      "  #{USERS}     http://127.0.0.1:3000/#{USERS}      http://127.0.0.1:6001 (random)",
      "  panel     http://127.0.0.1:3000/_boto"
    ]
    with_gateway_solution do |dir|
      run_command([], cwd: dir, out: out, free_port: free_ports(6001))
    end

    assert_includes out.string, "#{lines.join("\n")}\n"
  end
end
