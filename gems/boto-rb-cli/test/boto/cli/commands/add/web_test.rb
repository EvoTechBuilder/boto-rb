# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddWebTest < Minitest::Test
  include AddCommandHelpers

  # Runs in a child process with the solution folder as ARGV[0]; the secret is fixed, so the real ENV is never read.
  BOOT_SCRIPT = <<~'RUBY'
    require "boto"
    require "rack/mock"

    dir = ARGV.fetch(0)
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(dir, "Botofile")), root: dir,
                          env: { "BOTO_SECRET_KEY" => "t" * 64 }, warn_output: $stderr)
    response = Rack::MockRequest.new(boot.app("painel", env_name: "test"))
                                .get("/", "HTTP_HOST" => "example.org", "HTTP_ACCEPT" => "text/html")
    puts "STATUS #{response.status}", response.body
    boot.shutdown
  RUBY
  WEB_FILES = %w[
    src/endpoints/home/index.rb src/schemas/counter_schema.rb src/views/home/index.rb
    src/views/home/index.html.erb src/views/_layouts/application.html.erb
    src/components/.keep src/helpers/.keep src/assets/application.css src/assets/hooks/.keep
    config/app.rb config/plugins.rb config/environments/test/plugins.rb Dockerfile .gitignore
    test/test_helper.rb test/endpoints/home/index_test.rb test/views/home/index_test.rb
  ].freeze
  HOME_TESTS = %w[test/endpoints/home/index_test.rb test/views/home/index_test.rb].freeze

  def test_web_generates_the_project_files
    with_solution do |dir|
      out = StringIO.new
      assert_equal 0, add_command(%w[web painel], cwd: dir, out: out).call

      WEB_FILES.each { |file| assert File.file?(File.join(dir, "apps/painel", file)), file }
      assert_includes out.string, "create apps/painel/src/endpoints/home/index.rb"
      assert_includes out.string, "create apps/painel/src/views/home/index.rb"
      assert_includes read(dir, "apps/painel/src/endpoints/home/index.rb"), "< Boto::Endpoint"
      assert_includes read(dir, "apps/painel/src/views/home/index.rb"), "< Boto::View"
    end
  end

  def test_web_gemfile_has_the_web_and_security_gems
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call

      gemfile = read(dir, "apps/painel/Gemfile")
      assert_includes gemfile.lines.map(&:chomp), 'gem "boto-rb-web"'
      assert_includes gemfile.lines.map(&:chomp), 'gem "boto-rb-security"'
      refute_includes gemfile, "tailwind"
    end
  end

  def test_web_plugins_run_health_hosts_sessions_csrf_and_headers
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call

      plugins = read(dir, "apps/painel/config/plugins.rb")
      assert_equal %w[health hosts secure_headers sessions csrf], plugins.scan(/plugin\.use :(\w+)/).flatten
      refute_match(/\bif\b/, plugins)
    end
  end

  def test_web_test_environment_allows_the_mock_host
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call

      assert_includes read(dir, "apps/painel/config/environments/test/plugins.rb"), "example.org"
    end
  end

  def test_web_css_without_tool_is_plain
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call

      css = read(dir, "apps/painel/src/assets/application.css")
      refute_includes css, "@import"
      assert_includes css, "body { margin: 0; }"
    end
  end

  def test_css_tailwind_adds_the_gem_and_the_import
    with_solution do |dir|
      add_command(%w[web painel --css tailwind], cwd: dir).call

      assert_includes read(dir, "apps/painel/Gemfile"), %(gem "tailwindcss-ruby", "~> 4.0")
      css = read(dir, "apps/painel/src/assets/application.css")
      assert_includes css, %(@import "tailwindcss";)
      assert_includes css, %(@source "../views";)
      assert_includes css, %(@source "../helpers";)
    end
  end

  def test_css_with_another_value_is_refused_before_anything_is_written
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[web painel --css sass], cwd: dir).call }

      assert_includes error.message, %(invalid css "sass")
      refute_path_exists File.join(dir, "apps/painel")
    end
  end

  def test_css_on_another_template_is_refused
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[webapi api --css tailwind], cwd: dir).call }

      assert_includes error.message, "--css is only for the web template"
      refute_path_exists File.join(dir, "apps/api")
    end
  end

  def test_web_generated_ruby_files_have_valid_syntax_and_frozen_literal
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call

      files = Dir.glob(File.join(dir, "apps/painel/**/*.rb"))
      assert_operator files.size, :>, 4
      files.each do |file|
        out, status = Open3.capture2e(RbConfig.ruby, "-c", file)
        assert_predicate status, :success?, "#{file}: #{out}"
        assert_equal "# frozen_string_literal: true", File.readlines(file, chomp: true).first, file
      end
    end
  end

  # Child process for the same reason as the boot test: check reads config/app.rb, which loads boto/web.
  def test_web_passes_boto_check
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call
      check = %(exit Boto::CLI::Commands::Check.new([], out: $stdout, err: $stderr, cwd: ARGV.fetch(0), env: {}).call)

      out, status = Open3.capture2e(RbConfig.ruby, "-rbundler/setup", "-rboto/cli", "-e", check, dir)

      assert_predicate status, :success?, out
    end
  end

  # The web app registers its view extension when config/app.rb requires boto/web. That is process-wide, so the
  # boot runs in a child process: the other tests of this suite boot apps that must not see the views.
  def test_generated_web_app_boots_and_the_home_responds
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call

      out, status = Open3.capture2e(RbConfig.ruby, "-rbundler/setup", "-e", BOOT_SCRIPT, dir)

      assert_predicate status, :success?, out
      assert_includes out, "STATUS 200"
      assert_includes out, "Count: 0"
    end
  end

  def test_generated_home_tests_pass
    with_solution do |dir|
      add_command(%w[web painel], cwd: dir).call

      HOME_TESTS.each do |file|
        out, status = Open3.capture2e(RbConfig.ruby, "-rbundler/setup", "-Itest", file,
                                      chdir: File.join(dir, "apps/painel"))

        assert_predicate status, :success?, "#{file}: #{out}"
        assert_includes out, "0 failures"
      end
    end
  end
end
