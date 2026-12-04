# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunReloadTest < Minitest::Test
  include RunCommandHelpers

  def test_development_reload_watches_extra_top_level_folders
    assert_includes reload_output("src/utils/label.rb", "class #{FOLDERS_NAMESPACE}::Utils::Label; end\n"),
                    "(1 file changed)"
  end

  def test_development_reload_watches_the_declared_models_folder
    assert_includes reload_output("domain/models/order.rb", "class #{FOLDERS_NAMESPACE}::Order; end\n"),
                    "(1 file changed)"
  end

  def test_development_reload_ignores_reserved_folders
    refute_includes reload_output("scripts/seed.rb", "puts 1\n"), "Reloaded"
  end

  def test_development_reload_serves_the_changed_endpoint
    responses = []
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["webapi", RELOAD_API]])
      path = write_ping(dir, ping_source(1))
      script = lambda do |apps_by_port|
        responses << ping_version(apps_by_port.fetch(3000))
        write_ping(dir, ping_source(2))
        touch_future(path)
        responses << ping_version(apps_by_port.fetch(3000))
      end
      factory = ->(apps_by_port, host:, **) { ScriptedServer.new(apps_by_port, host: host, script: script) }

      Boto::CLI::Commands::Run.new([], out: StringIO.new, err: StringIO.new, cwd: dir,
                                       server_factory: factory, env: {}).call
    end

    assert_equal [1, 2], responses
  end
end
