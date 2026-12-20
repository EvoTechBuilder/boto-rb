# frozen_string_literal: true

require "test_helper"
require "boto/web"
require "support/generate_command_helpers"

class Boto::CLI::GenerateOidcLoginTest < Minitest::Test
  include GenerateCommandHelpers

  WEB_PROJECT = "painel"
  START_PATH = "apps/painel/src/endpoints/sessions/start.rb"
  CALLBACK_PATH = "apps/painel/src/endpoints/sessions/callback.rb"
  DESTROY_PATH = "apps/painel/src/endpoints/sessions/destroy.rb"
  START_TEST_PATH = "apps/painel/test/endpoints/sessions/start_test.rb"
  CALLBACK_TEST_PATH = "apps/painel/test/endpoints/sessions/callback_test.rb"
  DESTROY_TEST_PATH = "apps/painel/test/endpoints/sessions/destroy_test.rb"
  GEMFILE_PATH = "apps/painel/Gemfile"
  PLUGINS_PATH = "apps/painel/config/plugins.rb"
  OIDC_LINE = "  plugin.use :oidc\n"

  def setup
    super
    Boto::CLI::Commands::Add.new(["web", WEB_PROJECT], cwd: @dir, out: @out, err: @err).call
  end

  def test_writes_the_three_endpoints_with_their_tests
    declare_oidc
    generate(%w[oidc-login painel corp])

    [START_PATH, CALLBACK_PATH, DESTROY_PATH, START_TEST_PATH, CALLBACK_TEST_PATH, DESTROY_TEST_PATH].each do |path|
      assert_path_exists File.join(@dir, path)
    end
  end

  def test_start_redirects_to_the_provider_and_skips_auth
    declare_oidc
    generate(%w[oidc-login painel corp --skip-tests])

    source = read(START_PATH)
    assert_includes source, "class Painel::Sessions::Start < Boto::Endpoint\n"
    assert_includes source, %(  get "/login/:provider"\n)
    assert_includes source, "  skip :auth\n"
    assert_includes source, "  redirects\n"
    assert_includes source, "redirect_to oidc.authorization_url(provider, return_to:)"
  end

  def test_callback_completes_the_login_and_signs_in_by_issuer_and_subject
    declare_oidc
    generate(%w[oidc-login painel corp --skip-tests])

    source = read(CALLBACK_PATH)
    assert_includes source, %(  get "/login/:provider/callback"\n)
    assert_includes source, "  skip :auth\n"
    assert_includes source, "identity = oidc.complete(provider, code:, state:, iss:, error:)"
    assert_includes source, "identity.issuer and identity.subject"
    assert_includes source, "oidc.sign_in(email: identity.email, name: identity.name)"
    assert_includes source, "redirect_to identity.return_to"
  end

  def test_callback_accepts_a_provider_error_without_a_code
    declare_oidc
    generate(%w[oidc-login painel corp --skip-tests])

    source = read(CALLBACK_PATH)
    assert_includes source, "  param :code, String, required: false\n"
    assert_includes source, "  param :error, String, required: false\n"
    assert_includes source, "def call(provider:, state:, code: nil, iss: nil, error: nil)"
  end

  def test_callback_sends_a_failed_silent_login_to_the_interactive_one
    declare_oidc
    generate(%w[oidc-login painel corp --skip-tests])

    source = read(CALLBACK_PATH)
    assert_includes source, "  rescue Boto::Oidc::InteractionRequired => e\n"
    assert_includes source, "redirect_to oidc.authorization_url(provider, return_to: e.return_to)"
  end

  def test_destroy_signs_out_the_principal_provider_and_returns_home
    declare_oidc
    generate(%w[oidc-login painel corp --skip-tests])

    source = read(DESTROY_PATH)
    assert_includes source, %(  post "/logout"\n)
    refute_includes source, %(delete "/logout")
    assert_includes source, %(oidc.sign_out(provider: principal&.fetch(:provider, nil), return_to: "/"))
  end

  def test_skip_tests_writes_no_test_files
    declare_oidc
    generate(%w[oidc-login painel corp --skip-tests])

    refute_path_exists File.join(@dir, START_TEST_PATH)
    refute_path_exists File.join(@dir, CALLBACK_TEST_PATH)
    refute_path_exists File.join(@dir, DESTROY_TEST_PATH)
  end

  def test_generated_tests_pass_against_the_booted_project
    declare_oidc
    generate(%w[oidc-login painel corp])
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new)
    boot.load(WEB_PROJECT)

    [START_TEST_PATH, CALLBACK_TEST_PATH, DESTROY_TEST_PATH].each do |path|
      results = run_generated_test(path)

      assert_empty results.reject(&:passed?).map { [it.name, it.failures.map(&:message)] }
    end
  ensure
    boot&.shutdown
  end

  def test_refuses_a_project_without_the_oidc_gem_in_its_gemfile
    enable_oidc
    error = assert_raises(Boto::CLI::Error) { generate(%w[oidc-login painel corp]) }

    assert_includes error.message, %(gem "boto-rb-oidc")
    refute_path_exists File.join(@dir, START_PATH)
  end

  def test_refuses_a_project_without_sessions
    declare_oidc
    enable_oidc
    plugins = File.join(@dir, PLUGINS_PATH)
    File.write(plugins, File.read(plugins).sub(/  plugin\.use :sessions.*\n/, ""))
    error = assert_raises(Boto::CLI::Error) { generate(%w[oidc-login painel corp]) }

    assert_includes error.message, "has no :sessions"
    refute_path_exists File.join(@dir, START_PATH)
  end

  def test_refuses_a_project_without_the_oidc_plugin_and_names_the_provider
    declare_gem
    error = assert_raises(Boto::CLI::Error) { generate(%w[oidc-login painel corp]) }

    assert_includes error.message, "has no :oidc plugin"
    assert_includes error.message, "declare the provider corp"
    refute_path_exists File.join(@dir, START_PATH)
  end

  def test_refuses_a_provider_name_that_is_not_a_lowercase_word
    declare_oidc
    enable_oidc
    error = assert_raises(Boto::CLI::Error) { generate(["oidc-login", WEB_PROJECT, "Corp X"]) }

    assert_includes error.message, "provider names are lowercase words"
  end

  def test_existing_endpoint_is_refused_without_force
    declare_oidc
    enable_oidc
    generate(%w[oidc-login painel corp --skip-tests])
    error = assert_raises(Boto::CLI::Error) { generate(%w[oidc-login painel corp --skip-tests]) }

    assert_includes error.message, "already exists"
  end

  private

  # The gem line of the project's Gemfile, as `boto bundle` reads it.
  def declare_gem
    File.write(File.join(@dir, GEMFILE_PATH), %(gem "boto-rb-oidc"\n), mode: "a")
  end

  def declare_oidc
    declare_gem
    enable_oidc
  end

  def enable_oidc
    plugins = File.join(@dir, PLUGINS_PATH)
    File.write(plugins, File.read(plugins).sub("  plugin.use :csrf\n", "  plugin.use :csrf\n#{OIDC_LINE}"))
  end
end
