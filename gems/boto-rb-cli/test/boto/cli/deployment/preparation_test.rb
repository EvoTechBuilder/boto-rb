# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

class Boto::CLI::Deployment::PreparationTest < Minitest::Test
  BOTOFILE = <<~BOTOFILE
    solution "loja"
    project "pedidos", template: :webapi
    project "painel", template: :spa, refs: %w[pedidos] # front
  BOTOFILE
  FRESH_CLIENT = "export const fresh = true;\n"
  STALE_CLIENT = "export const stale = true;\n"
  SUCCEEDING_RUNNER = ->(_command, chdir:, env:) { true }

  # Stands in for Frontend::ClientSync: records the call and writes a fresh client under dir.
  class FakeClientSync
    def initialize(calls, root:, solution:, err:)
      @calls = calls
      @root = root
    end

    def write(name, dir:)
      @calls << [@root, name, dir]
      path = File.join(dir, "apps", name, "src/api/pedidos/client.ts")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, FRESH_CLIENT)
    end
  end

  def test_prepare_frontend_ships_alone_with_a_fresh_client
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      calls = []

      status = prepare(root, out, client_calls: calls)

      assert_equal 0, status
      refute_path_exists File.join(out, "apps/pedidos")
      assert_equal FRESH_CLIENT, File.read(File.join(out, "apps/painel/src/api/pedidos/client.ts"))
      refute_path_exists File.join(out, "apps/painel/src/api/pedidos/stale.ts")
      assert_equal [[root, "painel", out]], calls
      assert_equal %(solution "loja"\nproject "painel", template: :spa # front\n),
                   File.read(File.join(out, "Botofile"))
    end
  end

  def test_relative_out_is_resolved_from_the_folder_typed_in
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      status = prepare(root, out, client_calls: [], out_argument: "deploy", invoked_from: base)

      assert_equal 0, status
      assert_path_exists File.join(out, "Botofile")
    end
  end

  def test_prepare_frontend_with_gemfile_installs_its_group
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      write(root, "apps/painel/Gemfile", %(gem "boto-rb-telemetry"\n))
      calls = []

      assert_equal 0, prepare(root, out, client_calls: [], runner: recording(calls))

      assert_equal [%w[bundle install]], calls.map(&:first)
      assert_equal %(BUNDLE_WITHOUT: "development:test:boto_project_pedidos"), without_line(out)
      assert_path_exists File.join(out, "apps/painel/Gemfile")
    end
  end

  def test_prepare_frontend_without_gemfile_leaves_no_group_out
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      calls = []

      assert_equal 0, prepare(root, out, client_calls: [], runner: recording(calls))

      assert_equal [%w[bundle install]], calls.map(&:first)
      refute_includes without_line(out), "boto_project_painel"
      refute_path_exists File.join(out, "apps/painel/Gemfile")
    end
  end

  private

  def prepare(root, out, client_calls:, runner: SUCCEEDING_RUNNER, out_argument: out, invoked_from: nil)
    argv = ["painel", "--out", out_argument]
    solution = Boto::Botofile.load(File.join(root, "Botofile"))
    factory = lambda do |root:, solution:, err:|
      FakeClientSync.new(client_calls, root: root, solution: solution, err: err)
    end
    Boto::CLI::Deployment::Preparation.new(argv, out: StringIO.new, err: StringIO.new, cwd: root,
                                                 invoked_from: invoked_from, load_solution: -> { solution },
                                                 process_runner: runner, client_sync_factory: factory).call
  end

  def recording(calls)
    lambda do |command, chdir:, env:|
      calls << [command, chdir, env]
      true
    end
  end

  def without_line(out)
    File.read(File.join(out, ".bundle/config")).lines.find { it.start_with?("BUNDLE_WITHOUT") }.strip
  end

  def paths(base)
    [File.join(base, "loja"), File.join(base, "deploy")]
  end

  def write_solution(root)
    write(root, "Botofile", BOTOFILE)
    write(root, "apps/pedidos/src/endpoints/order.rb", "class Pedidos::Order; end\n")
    write(root, "apps/painel/package.json", "{}")
    write(root, "apps/painel/src/main.tsx", "x")
    write(root, "apps/painel/src/api/pedidos/client.ts", STALE_CLIENT)
    write(root, "apps/painel/src/api/pedidos/stale.ts", STALE_CLIENT)
    %w[Gemfile Gemfile.projects Gemfile.lock .ruby-version].each { write(root, it, "x") }
  end

  def write(root, relative_path, content)
    path = File.join(root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
