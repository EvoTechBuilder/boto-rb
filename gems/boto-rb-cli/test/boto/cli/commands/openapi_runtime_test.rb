# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "stringio"
require "tmpdir"

# boto openapi (and boto client, boto check, which use it) reads only the contract: a project whose plugins cannot
# start, with no migrated database and no secret in the environment, is still documented.
class Boto::CLI::OpenapiRuntimeTest < Minitest::Test
  PROJECT = "lockedapi"
  MISSING_SECRET = "BOTO_TEST_SECRET_THAT_IS_NEVER_SET"
  NO_PLUGINS = "# frozen_string_literal: true\n\nBoto::Plugin.configure { |_plugin| }\n"
  JWT_PLUGINS = <<~RUBY
    # frozen_string_literal: true

    Boto::Plugin.configure do |plugin|
      plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("#{MISSING_SECRET}") }
    end
  RUBY

  def test_documents_a_project_whose_secret_is_not_in_the_environment
    assert_documented(JWT_PLUGINS)
  end

  def test_documents_a_project_whose_tables_do_not_exist
    assert_documented(NO_PLUGINS)
  end

  private

  def assert_documented(plugins)
    Dir.mktmpdir do |root|
      dir = create_solution(root, plugins)
      out = StringIO.new

      assert_equal 0, Boto::CLI::Commands::Openapi.new([PROJECT], cwd: dir, out: out, err: StringIO.new).call
      assert_includes JSON.parse(out.string)["paths"].keys, "/products"
    end
  end

  # A model with a migration never run: its repository fails the :database start.
  def create_solution(root, plugins)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new(["runtime"], cwd: root, **quiet).call
    dir = File.join(root, "runtime")
    Boto::CLI::Commands::Add.new(["webapi", PROJECT], cwd: dir, **quiet).call
    Boto::CLI::Commands::Generate.new(["model", PROJECT, "product", "name:string"], cwd: dir, **quiet).call
    Boto::CLI::Commands::Generate.new(["endpoint", PROJECT, "products/index", "--skip-tests"], cwd: dir, **quiet).call
    config = File.join(dir, "apps", PROJECT, "config")
    File.write(File.join(config, "plugins.rb"), plugins)
    # The development file of the template swaps :auth for a bearer token; this test needs the :jwt above.
    FileUtils.rm_rf(File.join(config, "environments"))
    dir
  end
end
