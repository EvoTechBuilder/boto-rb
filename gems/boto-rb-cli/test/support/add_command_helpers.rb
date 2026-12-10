# frozen_string_literal: true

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

module AddCommandHelpers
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
  def with_api_app(dir, env_name:, env: {}, warn_output: StringIO.new)
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(dir, "Botofile")),
                          root: dir, env: env, warn_output: warn_output)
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
    File.write(File.join(dir, "apps/api/src/endpoints/ping.rb"), <<~RUBY)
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
