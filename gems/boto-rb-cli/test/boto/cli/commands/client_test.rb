# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
# Each test boots the webapi for real (as `boto openapi` does), so the solution is small.
class Boto::CLI::ClientCommandTest < Minitest::Test
  BOTOFILE = <<~BOTOFILE
    solution "loja"
    project "pedidos", template: :webapi
    project "painel", template: :spa, refs: ["pedidos"]
    project "admin", template: :spa, refs: ["pedidos"]
    project "vazio", template: :spa
  BOTOFILE
  FRONTENDS = %w[painel admin vazio].freeze
  CLIENT = "src/api/pedidos/client.ts"
  NOT_FRONTEND = %(project "pedidos" (webapi) is not a frontend; only spa projects have a client)

  def test_writes_every_frontend_when_no_project_is_named
    Dir.mktmpdir do |root|
      dir = create_solution(root)
      out = StringIO.new

      assert_equal 0, run_command([], dir: dir, out: out)

      assert_includes out.string, "write apps/painel/src/api"
      assert File.file?(File.join(dir, "apps/painel", CLIENT))
      assert File.file?(File.join(dir, "apps/admin", CLIENT))
      refute Dir.exist?(File.join(dir, "apps/vazio/src/api/pedidos"))
      assert File.file?(File.join(dir, "apps/vazio/src/api/boto/telemetry.ts"))
      assert File.file?(File.join(dir, "apps/vazio/src/api/boto/events.ts"))
      assert File.file?(File.join(dir, "apps/vazio/src/api/boto/sockets.ts"))
    end
  end

  # boto run generates the client with the solution already loaded: a second boot would make Zeitwerk refuse it.
  def test_sync_with_loaded_apps_matches_the_command_without_booting_again
    Dir.mktmpdir do |root|
      dir = create_solution(root)
      run_command(["painel"], dir: dir)
      plan = Boto::Botofile.load(File.join(dir, "Botofile"))
      boot = Boto::Boot.new(plan, root: dir)
      boot.app("pedidos", env_name: "development")
      sync = Boto::CLI::Frontend::ClientSync.new(root: dir, solution: plan, err: StringIO.new, apps: boot)

      assert_empty sync.stale("painel")
    ensure
      boot&.shutdown
    end
  end

  def test_boto_project_selects_the_frontend
    Dir.mktmpdir do |root|
      dir = create_solution(root)

      assert_equal 0, run_command([], dir: dir, env: { "BOTO_PROJECT" => "admin" })

      assert File.file?(File.join(dir, "apps/admin", CLIENT))
      refute_path_exists File.join(dir, "apps/painel", CLIENT)
    end
  end

  def test_check_exits_one_and_lists_the_missing_files_without_writing
    Dir.mktmpdir do |root|
      dir = create_solution(root)
      err = StringIO.new

      assert_equal 1, run_command(["painel", "--check"], dir: dir, err: err)

      assert_includes err.string, "apps/painel/src/api/pedidos/client.ts"
      refute_path_exists File.join(dir, "apps/painel", CLIENT)
    end
  end

  def test_check_exits_zero_when_the_client_is_fresh
    Dir.mktmpdir do |root|
      dir = create_solution(root)
      run_command(["painel"], dir: dir)
      out = StringIO.new

      assert_equal 0, run_command(["painel", "--check"], dir: dir, out: out)
      assert_includes out.string, "Client up to date"
    end
  end

  def test_webapi_project_is_refused
    Dir.mktmpdir do |root|
      dir = create_solution(root)

      error = assert_raises(Boto::CLI::Error) { run_command(["pedidos"], dir: dir) }
      assert_equal NOT_FRONTEND, error.message
    end
  end

  def test_unknown_project_raises
    Dir.mktmpdir do |root|
      dir = create_solution(root)

      error = assert_raises(Boto::CLI::Error) { run_command(["nope"], dir: dir) }
      assert_equal %(unknown project "nope"), error.message
    end
  end

  private

  def run_command(argv, dir: nil, out: StringIO.new, err: StringIO.new, env: {})
    Boto::CLI::Commands::Client.new(argv, out: out, err: err, cwd: dir, env: env).call
  end

  def create_solution(root)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new(["loja"], cwd: root, **quiet).call
    dir = File.join(root, "loja")
    Boto::CLI::Commands::Add.new(%w[webapi pedidos], cwd: dir, **quiet).call
    File.write(File.join(dir, "Botofile"), BOTOFILE)
    FRONTENDS.each { FileUtils.mkdir_p(File.join(dir, "apps", it)) }
    dir
  end
end
