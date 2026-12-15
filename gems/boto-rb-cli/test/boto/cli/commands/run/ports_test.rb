# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunPortsTest < Minitest::Test
  include RunCommandHelpers

  def test_the_process_and_the_root_env_do_not_set_a_project_port
    with_solution([%w[webapi rootenv]]) do |dir|
      File.write(File.join(dir, ".env"), "PORT=5555\n")

      assert_equal 0, run_command(%w[--no-reload], cwd: dir, env: { "PORT" => "6666" })
      assert_equal [3000], @server.apps_by_port.keys
    end
  end

  def test_project_port_replaces_the_sequence_and_the_sequence_skips_it
    with_solution([%w[webapi alpha], %w[webapi beta], %w[webapi gamma]]) do |dir|
      write_port(dir, "alpha", 3001)

      assert_equal 0, run_command(%w[--no-reload], cwd: dir)
      assert_equal [3000, 3001, 3002], @server.apps_by_port.keys.sort
      assert_equal 3001, @server.apps_by_port.fetch(3001).port
    end
  end

  def test_invalid_project_port_raises
    with_solution([%w[webapi alpha]]) do |dir|
      write_port(dir, "alpha", "abc")

      error = assert_raises(Boto::CLI::Error) { run_command([], cwd: dir) }
      assert_equal %(alpha: invalid PORT "abc"), error.message
    end
  end

  def test_projects_sharing_a_fixed_port_raise
    with_solution([["webapi", CATALOG], ["webapi", USERS]]) do |dir|
      write_port(dir, CATALOG, 4101)
      write_port(dir, USERS, 4101)

      error = assert_raises(Boto::CLI::Error) { run_command([], cwd: dir) }
      assert_equal "#{CATALOG} and #{USERS} both use PORT 4101", error.message
    end
  end

  def test_gateway_port_counts_for_the_fixed_port_conflicts
    with_gateway_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { run_command(%w[--port 4101], cwd: dir) }
      assert_equal "#{CATALOG} and #{GATEWAY} both use PORT 4101", error.message
    end
  end

  def test_named_service_takes_the_process_port_ahead_of_its_env
    with_solution([["webapi", CATALOG]]) do |dir|
      write_port(dir, CATALOG, 4200)

      assert_equal 0, run_command([CATALOG, "--no-reload"], cwd: dir, env: { "PORT" => "8080" })
      assert_equal [8080], @server.apps_by_port.keys
    end
  end

  def test_named_service_takes_the_env_port_without_a_process_port
    with_solution([["webapi", CATALOG]]) do |dir|
      write_port(dir, CATALOG, 4200)

      assert_equal 0, run_command([CATALOG, "--no-reload"], cwd: dir)
      assert_equal [4200], @server.apps_by_port.keys
    end
  end

  def test_named_service_without_any_port_takes_the_base_port
    assert_equal 0, run_command([BILLING], env: {})
    assert_equal [3000], @server.apps_by_port.keys
  end

  def test_explicit_port_beats_the_process_port_of_a_named_service
    with_solution([["webapi", CATALOG]]) do |dir|
      assert_equal 0, run_command([CATALOG, "--no-reload", "--port", "9000"], cwd: dir, env: { "PORT" => "8080" })
      assert_equal [9000], @server.apps_by_port.keys
    end
  end

  def test_process_port_zero_asks_a_free_port_for_a_named_service
    with_solution([["webapi", CATALOG]]) do |dir|
      assert_equal 0,
                   run_command([CATALOG, "--no-reload"], cwd: dir, env: { "PORT" => "0" }, free_port: free_ports(6001))
      assert_equal [6001], @server.apps_by_port.keys
    end
  end

  def test_invalid_process_port_raises_for_a_named_service
    with_solution([["webapi", CATALOG]]) do |dir|
      error = assert_raises(Boto::CLI::Error) { run_command([CATALOG], cwd: dir, env: { "PORT" => "abc" }) }
      assert_equal %(#{CATALOG}: invalid PORT "abc"), error.message
    end
  end

  def test_gateway_ignores_the_process_port
    with_gateway_solution do |dir|
      assert_equal 0, run_command([GATEWAY], cwd: dir, env: { "PORT" => "8080" }, free_port: free_ports(6001))

      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
    end
  end

  # As deployed: boto deploy prepare drops the gateway's refs, and the container hands it PORT.
  def test_gateway_without_refs_takes_the_process_port
    with_template_gems({ GATEWAY_TEMPLATE => true }, mounts_refs: [GATEWAY_TEMPLATE]) do
      with_solution([[GATEWAY_TEMPLATE, GATEWAY]]) do |dir|
        assert_equal 0, run_command([GATEWAY], cwd: dir, env: { "PORT" => "8080" })

        assert_equal [8080], @server.apps_by_port.keys
      end
    end
  end
end
