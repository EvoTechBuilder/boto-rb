# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddWebapiTest < Minitest::Test
  include AddCommandHelpers

  def test_webapi_generates_endpoint_and_helper
    with_solution do |dir|
      out = StringIO.new
      assert_equal 0, add_command(%w[webapi api], cwd: dir, out: out).call

      %w[src/endpoints src/models src/operations src/schemas test/endpoints test/schemas].each do |folder|
        assert File.file?(File.join(dir, "apps/api", folder, ".keep")), folder
      end
      refute_path_exists File.join(dir, "apps/api/endpoints")
      refute_path_exists File.join(dir, "apps/api/bin")
      refute_path_exists File.join(dir, "apps/api/src/endpoints/health.rb")
      refute_path_exists File.join(dir, "apps/api/src/schemas/health_schema.rb")
      assert_includes read(dir, "apps/api/test/test_helper.rb"), %(BOOT.app("api", env_name: "test"))
      assert_includes out.string, "create apps/api/test/config/health_test.rb"
      assert_includes out.string, "update Botofile"
    end
  end

  def test_generated_api_passes_boto_check
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call
      err = StringIO.new

      assert_equal 0, Boto::CLI::Commands::Check.new([], out: StringIO.new, err: err, cwd: dir, env: {}).call,
                   err.string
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
        refute_path_exists File.join(dir, "apps/api/config/environments", "#{env_name}.rb"), env_name
      end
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
        assert_predicate status, :success?, "#{file}: #{out}"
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

      # The tokens are read when :auth starts, so the database of production must be reachable first.
      env = { "DATABASE_URL" => "sqlite://#{File.join(dir, 'production.sqlite3')}" }
      error = assert_raises(Boto::App::BootError) { with_api_app(dir, env_name: "production", env:) { flunk "booted" } }
      assert_includes error.message, "plugin :auth failed to start"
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
end
