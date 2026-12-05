# frozen_string_literal: true

require "test_helper"

class Boto::CLI::PortAppsTest < Minitest::Test
  PORTS = {"painel" => 3000}.freeze
  RuntimeDouble = Struct.new(:calls) do
    def app_for(port) = [:reloading, port]
    def app(name, env_name:) = [name, env_name]
  end

  def test_with_reload_each_port_gets_a_reloading_app
    apps = Boto::CLI::Server::PortApps.build(RuntimeDouble.new([]), PORTS, env_name: "development", reloading: true)

    assert_equal({ 3000 => [:reloading, 3000] }, apps)
  end

  def test_without_reload_each_port_gets_the_app_of_its_project
    apps = Boto::CLI::Server::PortApps.build(RuntimeDouble.new([]), PORTS, env_name: "production", reloading: false)

    assert_equal({ 3000 => ["painel", "production"] }, apps)
  end
end
