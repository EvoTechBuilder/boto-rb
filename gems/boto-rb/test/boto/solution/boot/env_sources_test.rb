# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class BootEnvSourcesTest < Minitest::Test
  def test_the_port_of_the_run_overrides_the_project_port
    Dir.mktmpdir do |root|
      sources = Boto::Boot::EnvSources.new(root: root, env: {}, process_env: {}, ports: { "api" => 3001 })

      env = sources.project_env("api", root, "test")

      assert_equal "3001", env["PORT"]
      assert_equal Boto::Boot::RUN_SOURCE, env.source("PORT")
    end
  end

  def test_without_a_port_the_project_has_no_port_layer
    Dir.mktmpdir do |root|
      sources = Boto::Boot::EnvSources.new(root: root, env: {}, process_env: {}, ports: {})

      assert_nil sources.project_env("api", root, "test")["PORT"]
    end
  end
end
