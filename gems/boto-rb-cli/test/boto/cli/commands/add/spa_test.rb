# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddSpaTest < Minitest::Test
  include AddCommandHelpers

  def test_spa_generates_the_frontend_with_its_gemfile_and_plugins
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      assert_includes read(dir, "apps/painel/Gemfile"), %(gem "boto-rb-telemetry")
      plugins = read(dir, "apps/painel/config/plugins.rb")
      assert_includes plugins, "plugin.use :health"
      assert_includes plugins, "plugin.use :telemetry, browser: {}"
      assert_no_template_leftovers(File.join(dir, "apps/painel"))
      package = JSON.parse(read(dir, "apps/painel/package.json"))
      assert_equal "painel", package["name"]
      assert_equal "tsc -b && vite build", package.dig("scripts", "build")
      assert_equal "6.3.5", package.dig("devDependencies", "vite")
      assert_includes read(dir, "apps/painel/Dockerfile"), "boto deploy prepare ${PROJECT} --out /prepared"
      assert_includes read(dir, "apps/painel/src/App.tsx"), "<h1>painel</h1>"
    end
  end

  def test_spa_starts_telemetry_before_the_render_and_measures_web_vitals
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      main = read(dir, "apps/painel/src/main.tsx")
      assert_includes main, %(import { startTelemetry } from "./api/boto/telemetry";)
      assert main.index("startTelemetry();") < main.index("createRoot("), "startTelemetry runs before the render"
      package = JSON.parse(read(dir, "apps/painel/package.json"))
      assert_equal "4.2.4", package.dig("dependencies", "web-vitals")
    end
  end

  def test_spa_vite_config_reads_the_variables_boto_run_sets
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      config = read(dir, "apps/painel/vite.config.ts")
      %w[BOTO_BASE_PATH BOTO_HMR_PORT BOTO_PROXY].each { assert_includes config, "process.env.#{_1}" }
    end
  end

  def test_spa_bin_scripts_are_executable_and_valid_ruby
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      assert_includes read(dir, "apps/painel/bin/boto"), %(ENV["BOTO_PROJECT"] = "painel")
      %w[boto console].each do |script|
        file = File.join(dir, "apps/painel/bin", script)
        assert_equal 0o755, File.stat(file).mode & 0o777, script
        out, status = Open3.capture2e(RbConfig.ruby, "-c", file)
        assert status.success?, "#{file}: #{out}"
      end
    end
  end

  def test_spa_with_refs_writes_the_client_and_the_env_example
    with_solution do |dir|
      add_command(%w[webapi pedidos], cwd: dir).call
      out = StringIO.new
      assert_equal 0, add_command(%w[spa painel --refs pedidos], cwd: dir, out: out).call

      assert File.file?(File.join(dir, "apps/painel/src/api/pedidos/client.ts"))
      assert File.file?(File.join(dir, "apps/painel/src/api/pedidos/types.ts"))
      assert_includes out.string, "create apps/painel/src/api/pedidos/client.ts"
      assert_includes read(dir, "apps/painel/.env.example"), "# VITE_BOTO_API_PEDIDOS=https://api.exemplo.com"
    end
  end

  def test_spa_is_declared_in_the_botofile_and_gets_a_bundle_group
    with_solution do |dir|
      add_command(%w[webapi pedidos], cwd: dir).call
      add_command(%w[spa painel --refs pedidos], cwd: dir).call

      assert_includes read(dir, "Botofile"), %(project "painel", template: :spa, refs: %w[pedidos])
      gemfile = read(dir, "Gemfile.projects")
      assert_includes gemfile, "boto_project_pedidos"
      assert_match(/^gem "boto-rb-telemetry", "~> [\d.]+", group: \[:boto_project_painel\]$/, gemfile)
    end
  end

  def test_new_spa_keeps_its_own_bin_scripts_and_passes_the_gem_check
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      assert_includes read(dir, "apps/painel/bin/boto"), %(ENV["BOTO_PROJECT"] = "painel")
      assert_includes read(dir, "apps/painel/Gemfile"), %(gem "boto-rb-telemetry")
      gems = Boto::CLI::Gemfiles::GemCheck.new(Boto::Botofile.load(File.join(dir, "Botofile")), root: dir)
      assert_empty gems.gemfile_problems
      assert_empty gems.plugin_problems(["painel"])
    end
  end

  def test_spa_in_a_legacy_solution_gets_no_gemfile_and_no_gemfile_projects_warning
    with_solution do |dir|
      File.write(File.join(dir, "Gemfile"), %(source "https://rubygems.org"\n))
      out = StringIO.new
      add_command(%w[spa painel], cwd: dir, out: out).call

      refute File.exist?(File.join(dir, "apps/painel/Gemfile"))
      assert File.file?(File.join(dir, "apps/painel/config/plugins.rb"))
      refute_includes out.string, "Gemfile.projects"
      gems = Boto::CLI::Gemfiles::GemCheck.new(Boto::Botofile.load(File.join(dir, "Botofile")), root: dir)
      assert_empty gems.gemfile_problems
    end
  end

  def test_spa_without_a_gemfile_from_before_gets_no_bundle_group
    with_solution do |dir|
      add_command(%w[webapi pedidos], cwd: dir).call
      add_command(%w[spa painel], cwd: dir).call
      File.delete(File.join(dir, "apps/painel/Gemfile"))
      add_command(%w[webapi faturas], cwd: dir).call

      gemfile = read(dir, "Gemfile.projects")
      assert_includes gemfile, "boto_project_faturas"
      refute_includes gemfile, "boto_project_painel"
    end
  end

  def test_spa_prints_the_next_step
    with_solution do |dir|
      out = StringIO.new
      add_command(%w[spa painel], cwd: dir, out: out).call

      assert_includes out.string, "next: cd apps/painel && npm install"
    end
  end
end
