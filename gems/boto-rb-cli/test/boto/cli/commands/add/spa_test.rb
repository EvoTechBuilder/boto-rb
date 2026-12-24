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
      assert_equal "8.4.1", package.dig("devDependencies", "vite")
      assert_includes read(dir, "apps/painel/Dockerfile"), "boto deploy prepare ${PROJECT} --out /prepared"
      assert_includes read(dir, "apps/painel/src/App.tsx"), "<h1>painel</h1>"
    end
  end

  def test_spa_starts_telemetry_before_the_render_and_measures_web_vitals
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      main = read(dir, "apps/painel/src/main.tsx")
      assert_includes main, %(import { startTelemetry } from "./api/boto/telemetry";)
      assert_operator main.index("startTelemetry();"), :<, main.index("createRoot("),
                      "startTelemetry runs before the render"
      package = JSON.parse(read(dir, "apps/painel/package.json"))
      assert_equal "6.2.3", package.dig("dependencies", "web-vitals")
    end
  end

  def test_spa_vite_config_reads_the_variables_boto_run_sets
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      config = read(dir, "apps/painel/vite.config.ts")
      %w[BOTO_BASE_PATH BOTO_HMR_PORT BOTO_PROXY].each { assert_includes config, "process.env.#{it}" }
    end
  end

  def test_spa_vite_config_proxies_websockets_with_the_origin_of_the_api
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      config = read(dir, "apps/painel/vite.config.ts")
      assert_includes config, "ws: true,"
      assert_includes config, "rewriteWsOrigin: true,"
    end
  end

  def test_spa_vite_config_prefixes_the_cookie_path_of_each_proxied_api
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      config = read(dir, "apps/painel/vite.config.ts")
      assert_includes config, 'proxy.on("proxyRes"'
      assert_includes config, "export function prefixCookiePath(cookie: string, prefix: string): string"
      assert_includes config, "prefixCookiePath(cookie, prefix)"
    end
  end

  def test_spa_type_checks_the_vite_config_with_the_node_types
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      references = JSON.parse(read(dir, "apps/painel/tsconfig.json"))["references"].map { it["path"] }
      assert_equal %w[./tsconfig.app.json ./tsconfig.node.json], references
      assert_equal ["src"], JSON.parse(read(dir, "apps/painel/tsconfig.app.json"))["include"]
      node = JSON.parse(read(dir, "apps/painel/tsconfig.node.json"))
      assert_equal ["vite.config.ts"], node["include"]
      assert_equal ["node"], node.dig("compilerOptions", "types")
      assert_equal "26.6.11", JSON.parse(read(dir, "apps/painel/package.json")).dig("devDependencies", "@types/node")
    end
  end

  def test_spa_has_no_project_bin_folder
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

      refute_path_exists File.join(dir, "apps/painel/bin")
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

  def test_new_spa_passes_the_gem_check
    with_solution do |dir|
      add_command(%w[spa painel], cwd: dir).call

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

      refute_path_exists File.join(dir, "apps/painel/Gemfile")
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
