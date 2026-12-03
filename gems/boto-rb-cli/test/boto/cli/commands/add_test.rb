# frozen_string_literal: true

require "test_helper"
require "erb"
require "fileutils"
require "json"
require "open3"
require "rack/mock"
require "rbconfig"
require "stringio"
require "support/fake_template_gem"
require "tmpdir"
require "yaml"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddCommandTest < Minitest::Test
  def setup
    @gem = FakeTemplateGem.new
    @gem.write_file("demo", "config/app.rb.erb",
                    "namespace=<%= namespace %> refs=<%= refs.inspect %> template=<%= template.inspect %>\n")
    @gem.declare("demo", http: true)
    @gem.activate
  end

  def teardown
    @gem.cleanup
  end

  def test_webapi_generates_endpoint_and_helper
    with_solution do |dir|
      out = StringIO.new
      assert_equal 0, add_command(%w[webapi api], cwd: dir, out: out).call

      %w[endpoints schemas test/endpoints test/schemas].each do |folder|
        assert File.file?(File.join(dir, "apps/api", folder, ".keep")), folder
      end
      refute File.exist?(File.join(dir, "apps/api/endpoints/health.rb"))
      refute File.exist?(File.join(dir, "apps/api/schemas/health_schema.rb"))
      assert_includes read(dir, "apps/api/test/test_helper.rb"), %(BOOT.app("api", env_name: "test"))
      assert_includes out.string, "create apps/api/test/config/health_test.rb"
      assert_includes out.string, "update Botofile"
    end
  end

  def test_webapi_generates_security_config_and_health_probes
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      plugins = read(dir, "apps/api/config/plugins.rb")
      assert_includes plugins, "plugin.use :auth"
      assert_includes plugins, "plugin.use :health"
      refute_includes read(dir, "apps/api/config/app.rb"), "app.use"
      assert_includes read(dir, "apps/api/test/config/health_test.rb"), "/health/live"
    end
  end

  def test_webapi_generates_plugin_files_per_environment
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      %w[development test production].each do |env_name|
        assert File.file?(File.join(dir, "apps/api/config/environments", env_name, "plugins.rb")), env_name
        refute File.exist?(File.join(dir, "apps/api/config/environments", "#{env_name}.rb")), env_name
      end
    end
  end

  def test_gateway_generates_the_dockerfile_and_the_production_auth
    with_solution do |dir|
      out = StringIO.new
      assert_equal 0, add_command(%w[gateway borda], cwd: dir, out: out).call

      assert_includes out.string, "create apps/borda/Dockerfile"
      assert_includes read(dir, "apps/borda/config/environments/production/plugins.rb"),
                      "plugin.use :auth, strategy: :basic"
    end
  end

  # :gateway lives in boto-rb-gateway; without the gem in the project's Gemfile the deployed gateway does not boot.
  def test_gateway_project_gemfile_declares_the_template_gem
    with_solution do |dir|
      add_command(%w[gateway borda], cwd: dir).call

      assert_includes read(dir, "apps/borda/Gemfile"), 'gem "boto-rb-gateway"'
    end
  end

  def test_official_template_does_not_declare_a_template_gem
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      refute_includes read(dir, "apps/api/Gemfile"), 'gem "boto-rb"'
    end
  end

  def test_webapi_plugins_read_secrets_without_branches
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      plugins = read(dir, "apps/api/config/plugins.rb")
      assert_includes plugins, %(tokens: -> { plugin.env.fetch("API_TOKENS").split(",") })
      refute_includes plugins, "default_tokens"
      refute_match(/\bif\b/, plugins)
    end
  end

  def test_webapi_generated_ruby_files_have_valid_syntax_and_frozen_literal
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      files = Dir.glob(File.join(dir, "apps/api/**/*.rb"))
      assert_operator files.size, :>, 5
      files.each do |file|
        out, status = Open3.capture2e(RbConfig.ruby, "-c", file)
        assert status.success?, "#{file}: #{out}"
        assert_equal "# frozen_string_literal: true", File.readlines(file, chomp: true).first, file
      end
    end
  end

  def test_generated_api_boots_without_deprecation_warnings
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call
      warnings = StringIO.new

      with_api_app(dir, env_name: "development", warn_output: warnings) { |_app| }

      assert_empty warnings.string
    end
  end

  def test_generated_api_boots_in_development_and_test_without_env_vars
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call
      write_ping(dir)

      { "development" => "dev-token", "test" => "test-token" }.each do |env_name, token|
        assert_token_accepted(dir, env_name: env_name, token: token)
      end
    end
  end

  def test_generated_api_in_production_fails_at_boot_without_api_tokens
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      error = assert_raises(KeyError) { with_api_app(dir, env_name: "production") { flunk "booted" } }
      assert_includes error.message, "API_TOKENS"
    end
  end

  def test_webapi_declares_project_in_botofile
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      assert_equal %w[api], projects(dir)
    end
  end

  def test_webapi_generates_no_template_leftovers
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      assert_no_template_leftovers(File.join(dir, "apps", "api"))
    end
  end

  def test_library_generates_keep_files_and_helper
    with_solution do |dir|
      add_command(%w[library domain], cwd: dir).call

      assert File.file?(File.join(dir, "libs/domain/operations/.keep"))
      assert File.file?(File.join(dir, "libs/domain/models/.keep"))
      assert File.file?(File.join(dir, "libs/domain/schemas/.keep"))
      helper = read(dir, "libs/domain/test/test_helper.rb")
      assert_includes helper, %(BOOT.load("domain"))
      refute_includes helper, "rack/mock"
      assert_no_template_leftovers(File.join(dir, "libs", "domain"))
    end
  end

  def test_library_creates_libs_folder_on_add
    with_solution do |dir|
      refute File.directory?(File.join(dir, "libs"))

      add_command(%w[library dominio], cwd: dir).call

      assert File.directory?(File.join(dir, "libs/dominio"))
    end
  end

  def test_underscored_name_gets_camel_case_namespace
    with_solution do |dir|
      add_command(%w[webapi order_items], cwd: dir).call

      assert_includes read(dir, "apps/order_items/test/config/health_test.rb"), "class OrderItemsHealthTest"
    end
  end

  def test_unknown_template_lists_the_registry
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[nope x], cwd: dir).call }
      assert_equal Boto::Templates.unknown_message("nope"), error.message
    end
  end

  def test_template_without_files_raises
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[worker x], cwd: dir).call }
      assert_equal "template :worker has no files yet", error.message
      refute File.exist?(File.join(dir, "workers/x"))
    end
  end

  def test_gem_template_generates_files_and_declares_project
    with_solution do |dir|
      out = StringIO.new
      assert_equal 0, add_command(%w[demo x], cwd: dir, out: out).call

      assert_equal "namespace=X refs=[] template=:demo\n", read(dir, "apps/x/config/app.rb")
      assert_includes out.string, "create apps/x/config/app.rb"
      assert_includes read(dir, "Botofile"), %(project "x", template: :demo)
    end
  end

  def test_refs_are_written_to_the_botofile_and_the_templates
    with_solution do |dir|
      add_command(%w[library dominio], cwd: dir).call
      add_command(%w[library faturas], cwd: dir).call

      add_command(%w[demo pedidos --refs dominio,faturas], cwd: dir).call

      assert_includes read(dir, "Botofile"), %(project "pedidos", template: :demo, refs: %w[dominio faturas])
      assert_equal "namespace=Pedidos refs=[\"dominio\", \"faturas\"] template=:demo\n",
                   read(dir, "apps/pedidos/config/app.rb")
      assert_equal %w[dominio faturas pedidos], projects(dir)
    end
  end

  def test_unknown_ref_raises_and_writes_nothing
    with_solution do |dir|
      botofile = read(dir, "Botofile")

      error = assert_raises(Boto::CLI::Error) { add_command(%w[demo x --refs ghost], cwd: dir).call }

      assert_equal %(unknown project "ghost"), error.message
      assert_equal botofile, read(dir, "Botofile")
      refute File.exist?(File.join(dir, "apps/x"))
    end
  end

  def test_empty_ref_in_list_raises
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[demo x --refs a,,b], cwd: dir).call }
      assert_equal %(invalid refs "a,,b"), error.message
    end
  end

  def test_invalid_botofile_line_writes_nothing
    with_solution do |dir|
      add_command(%w[library dominio], cwd: dir).call
      botofile = read(dir, "Botofile")

      assert_raises(Boto::Botofile::InvalidError) { add_command(%w[demo x --refs dominio,dominio], cwd: dir).call }

      assert_equal botofile, read(dir, "Botofile")
      refute File.exist?(File.join(dir, "apps/x"))
    end
  end

  def test_help_lists_only_templates_with_files
    help = Boto::CLI::Commands::Add.help

    assert_includes help, "Usage: boto add <template> <name> [--refs a,b]"
    # Other gems in the bundle (boto-rb-gateway) add their templates too, so check the ones this test owns.
    templates = help[/Templates: (.*)$/, 1].split(", ")
    assert_empty %w[demo library webapi] - templates
    refute_includes help, "worker"
  end

  def test_invalid_name_raises
    with_solution do |dir|
      ["Api", "1api", "../x", ""].each do |name|
        error = assert_raises(Boto::CLI::Error) { add_command(["webapi", name], cwd: dir).call }
        assert_equal %(invalid project name "#{name}"), error.message
      end
    end
  end

  def test_duplicate_project_raises
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      error = assert_raises(Boto::CLI::Error) { add_command(%w[library api], cwd: dir).call }
      assert_equal %(project "api" already exists), error.message
    end
  end

  def test_existing_target_directory_raises
    with_solution do |dir|
      FileUtils.mkdir_p(File.join(dir, "apps", "api"))

      error = assert_raises(Boto::CLI::Error) { add_command(%w[webapi api], cwd: dir).call }
      assert_equal %(directory "apps/api" already exists), error.message
    end
  end

  def test_missing_arguments_raise_usage
    with_solution do |dir|
      [[], ["webapi"]].each do |argv|
        error = assert_raises(Boto::CLI::Error) { add_command(argv, cwd: dir).call }
        assert_equal Boto::CLI::Commands::Add::USAGE, error.message
      end
    end
  end

  def test_missing_botofile_raises
    Dir.mktmpdir do |dir|
      assert_raises(Boto::CLI::Error) { add_command(%w[webapi api], cwd: dir).call }
    end
  end

  def test_botofile_without_final_newline_stays_valid
    with_solution do |dir|
      File.write(File.join(dir, "Botofile"), %(solution "shop"))

      add_command(%w[webapi api], cwd: dir).call

      assert_equal %w[api], projects(dir)
    end
  end

  def test_webapi_generates_database_config_with_env_placeholders
    with_solution do |dir|
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      config = read(dir, "apps/api/config/database.yml")
      assert_includes config, %(<%= env.fetch("DATABASE_URL", "sqlite://db/development.sqlite3") %>)
      assert_includes config, %(<%= env.fetch("DATABASE_URL", "sqlite://db/test.sqlite3") %>)
      assert_includes out.string, "create apps/api/config/database.yml"
      config = rendered_database(dir, "api", { "DATABASE_URL" => "sqlite://db/api.sqlite3", "DB_POOL" => "3" })
      assert_equal ["sqlite://db/api.sqlite3"] * 3, %w[development test production].map { |env_name| config[env_name]["url"] }
    end
  end

  def test_database_config_follows_the_botofile_driver
    with_solution do |dir|
      File.write(File.join(dir, "Botofile"), read(dir, "Botofile").sub("database :sqlite", "database :postgres"))

      add_command(%w[webapi api], cwd: dir).call

      assert_includes read(dir, "apps/api/config/database.yml"), "postgres://localhost/shop_api_test"
    end
  end

  def test_database_config_is_rendered_from_the_env_in_production
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      config = rendered_database(dir, "api", { "DATABASE_URL" => "postgres://db/api", "DB_POOL" => "3" })
      assert_equal({ "url" => "postgres://db/api", "pool" => 3 }, config["production"])
    end
  end

  def test_library_generates_no_database_config
    with_solution do |dir|
      add_command(%w[library domain], cwd: dir).call

      refute File.exist?(File.join(dir, "libs/domain/config/database.yml"))
    end
  end

  def test_database_gems_missing_from_the_gemfile_are_added_with_a_note
    with_solution do |dir|
      File.write(File.join(dir, "Gemfile"), %(source "https://rubygems.org"\n))
      out = StringIO.new

      add_command(%w[webapi api], cwd: dir, out: out).call

      gemfile = read(dir, "Gemfile")
      assert_includes gemfile, %(gem "boto-rb-data", "~> #{Boto::CLI::VERSION}")
      assert_includes gemfile, %(gem "sqlite3", "~> 2.0")
      assert_includes out.string, "update Gemfile"
      assert_includes out.string, "Run bundle install to install the database gems."
    end
  end

  def test_webapi_writes_project_gemfile_with_its_gems
    with_solution do |dir|
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      gemfile = read(dir, "apps/api/Gemfile")
      assert_includes gemfile.lines.map(&:chomp), 'gem "boto-rb-security"'
      assert_includes gemfile.lines.map(&:chomp), 'gem "boto-rb-data"'
      assert_includes gemfile, %(gem "sqlite3", "~> 2.0")
      assert_includes out.string, "create apps/api/Gemfile"
    end
  end

  def test_library_project_gemfile_has_no_gems
    with_solution do |dir|
      add_command(%w[library domain], cwd: dir).call

      assert_equal %(# Gems this project uses. Run `boto bundle` after changing this file.\n) \
                   + %(source "https://rubygems.org"\n), read(dir, "libs/domain/Gemfile")
    end
  end

  def test_new_solution_leaves_the_root_gemfile_alone
    with_solution do |dir|
      before = read(dir, "Gemfile")
      add_command(%w[webapi api], cwd: dir).call

      assert_equal before, read(dir, "Gemfile")
    end
  end

  def test_new_solution_regenerates_gemfile_projects_and_says_to_bundle
    with_solution do |dir|
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      gemfile_projects = read(dir, "Gemfile.projects")
      assert_match(/^gem "boto-rb-security", .*:boto_project_api/, gemfile_projects)
      assert_match(/^gem "sqlite3", .*:boto_project_api/, gemfile_projects)
      assert_includes out.string, "update Gemfile.projects"
      assert_includes out.string, "Run boto bundle to install the project's gems."
      refute_includes out.string, "Run bundle install"
    end
  end

  def test_webapi_generates_dockerfile_with_the_project_and_the_solution_ruby
    with_solution do |dir|
      File.write(File.join(dir, ".ruby-version"), "3.4.5\n")
      add_command(%w[webapi api], cwd: dir).call

      dockerfile = read(dir, "apps/api/Dockerfile")
      assert_includes dockerfile, "ARG RUBY_VERSION=3.4.5\n"
      assert_includes dockerfile, "ARG PROJECT=api\n"
      assert_includes dockerfile, "docker build -f apps/api/Dockerfile -t api ."
      assert_includes dockerfile.partition("FROM ").last, "ARG PROJECT\n"
      assert_includes dockerfile, "USER boto"
      assert_includes dockerfile, "BUNDLE_APP_CONFIG=/app/.bundle"
      assert_includes dockerfile, "target=/root/.bundle/config"
      assert_no_template_leftovers(File.join(dir, "apps", "api"))
    end
  end

  def test_dockerfile_installs_libpq_only_with_postgres
    with_solution(database: "postgres") do |dir|
      add_command(%w[webapi api], cwd: dir).call

      dockerfile = read(dir, "apps/api/Dockerfile")
      assert_includes dockerfile, "libpq-dev"
      assert_includes dockerfile, "libpq5"
    end
  end

  def test_dockerfile_installs_no_database_packages_with_sqlite
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      dockerfile = read(dir, "apps/api/Dockerfile")
      refute_includes dockerfile, "libpq"
      refute_includes dockerfile, "libmariadb"
      assert_includes dockerfile, "build-essential"
    end
  end

  def test_missing_dockerignore_is_created_from_the_template
    with_solution do |dir|
      File.delete(File.join(dir, ".dockerignore"))
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      assert_includes read(dir, ".dockerignore"), "**/db/*.sqlite3\n"
      assert_includes out.string, "create .dockerignore"
    end
  end

  def test_existing_dockerignore_is_kept
    with_solution do |dir|
      File.write(File.join(dir, ".dockerignore"), "mine\n")
      add_command(%w[webapi api], cwd: dir).call

      assert_equal "mine\n", read(dir, ".dockerignore")
    end
  end

  def test_legacy_solution_keeps_gems_in_the_root_gemfile
    with_solution do |dir|
      File.write(File.join(dir, "Gemfile"), %(source "https://rubygems.org"\n))
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      assert_includes read(dir, "Gemfile"), %(gem "boto-rb-data")
      assert_includes out.string, "update Gemfile"
      refute File.exist?(File.join(dir, "apps/api/Gemfile"))
      refute_includes out.string, "Gemfile.projects"
      assert File.file?(File.join(dir, "apps/api/Dockerfile"))
    end
  end

  def test_missing_gemfile_raises_and_writes_nothing
    with_solution do |dir|
      botofile = read(dir, "Botofile")
      File.delete(File.join(dir, "Gemfile"))

      error = assert_raises(Boto::CLI::Error) { add_command(%w[webapi api], cwd: dir).call }

      assert_equal "Gemfile not found in #{dir}", error.message
      assert_equal botofile, read(dir, "Botofile")
      refute File.exist?(File.join(dir, "apps/api"))
    end
  end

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

  private

  def rendered_database(dir, project, env)
    template = read(dir, "apps/#{project}/config/database.yml")
    YAML.safe_load(ERB.new(template).result_with_hash(env: env), permitted_classes: [], aliases: false)
  end

  def with_solution(database: nil)
    argv = database ? ["shop", "--database", database] : ["shop"]
    Dir.mktmpdir do |tmp|
      Boto::CLI::Commands::New.new(argv, out: StringIO.new, err: StringIO.new, cwd: tmp).call
      yield File.join(tmp, "shop")
    end
  end

  def add_command(argv, cwd:, out: StringIO.new)
    Boto::CLI::Commands::Add.new(argv, out: out, err: StringIO.new, cwd: cwd)
  end

  # Boots the generated api with an empty env, so the test never reads or writes the real ENV.
  def with_api_app(dir, env_name:, warn_output: StringIO.new)
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(dir, "Botofile")),
                          root: dir, env: {}, warn_output: warn_output)
    yield boot.app("api", env_name: env_name)
  ensure
    boot&.shutdown
  end

  def assert_token_accepted(dir, env_name:, token:)
    with_api_app(dir, env_name: env_name) do |app|
      request = Rack::MockRequest.new(app)
      assert_equal 200, request.get("/ping", "HTTP_AUTHORIZATION" => "Bearer #{token}").status, env_name
      assert_equal 401, request.get("/ping", "HTTP_AUTHORIZATION" => "Bearer wrong").status, env_name
    end
  end

  def write_ping(dir)
    File.write(File.join(dir, "apps/api/endpoints/ping.rb"), <<~RUBY)
      # frozen_string_literal: true

      class Api::Ping < Boto::Endpoint
        get "/ping"

        def call = { ok: true }
      end
    RUBY
  end

  def read(dir, relative)
    File.read(File.join(dir, relative))
  end

  def projects(dir)
    Boto::Botofile.load(File.join(dir, "Botofile")).projects.map(&:name)
  end

  def assert_no_template_leftovers(project_dir)
    leftovers = Dir.glob("**/*", base: project_dir).select do |path|
      path.end_with?(".erb")
    end
    assert_empty leftovers
  end
end
