# frozen_string_literal: true

require "boto/database"
require "fileutils"
require "stringio"
require "support/fake_template_gem"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
module GenerateCommandHelpers
  SOLUTION_NAME = "shop"
  PROJECT = "catalogo"
  OTHER_PROJECT = "pedidos"
  CLOCK_TIME = Time.utc(2026, 11, 27, 13, 5, 9)
  PRODUCT_MIGRATION_PATH = "apps/catalogo/db/migrations/20261127130509_create_products.rb"
  PRODUCT_MIGRATION_NEXT_PATH = "apps/catalogo/db/migrations/20261127130510_create_products.rb"
  # Every field type, optional and required, plus a reference to category (generated first by the tests using it).
  ALL_TYPE_FIELDS = %w[name:string{120} description:text? price:decimal{10,2} stock:integer? popularity:bigint?
                       weight:float? active:boolean? released_on:date? published_at:time? metadata:json?
                       external_id:uuid? category:references].freeze
  UUID_BOTOFILE = <<~BOTOFILE
    solution "shop"

    ids :uuid_v7

    project "catalogo", template: :webapi
    project "pedidos", template: :webapi
  BOTOFILE
  SCHEMA_PATH = "apps/catalogo/src/schemas/product_schema.rb"
  SCHEMA_TEST_PATH = "apps/catalogo/test/schemas/product_schema_test.rb"
  MODEL_PATH = "apps/catalogo/src/models/product.rb"
  MODEL_TEST_PATH = "apps/catalogo/test/models/product_test.rb"
  ENDPOINT_PATH = "apps/catalogo/src/endpoints/products/show.rb"
  ENDPOINT_TEST_PATH = "apps/catalogo/test/endpoints/products/show_test.rb"
  CREATE_ENDPOINT_PATH = "apps/catalogo/src/endpoints/products/create.rb"
  CREATE_ENDPOINT_TEST_PATH = "apps/catalogo/test/endpoints/products/create_test.rb"
  SEARCH_ENDPOINT_TEST_PATH = "apps/catalogo/test/endpoints/products/search_test.rb"
  OPERATION_PATH = "apps/catalogo/src/operations/create_product.rb"
  OPERATION_TEST_PATH = "apps/catalogo/test/operations/create_product_test.rb"

  def setup
    @root = Dir.mktmpdir
    @dir = create_solution(@root)
    @out = StringIO.new
    @err = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  private

  # Rewrites the Botofile so that PROJECT declares the given paths, as `paths:` in the project line.
  def declare_paths(paths)
    File.write(File.join(@dir, "Botofile"), <<~BOTOFILE)
      solution "#{SOLUTION_NAME}"

      project "#{PROJECT}", template: :webapi, paths: #{paths.inspect}
      project "#{OTHER_PROJECT}", template: :webapi
    BOTOFILE
  end

  FixedClock = Struct.new(:time) do
    def now = time
  end

  def generate_product_and_tag
    generate(%w[model catalogo product --skip-repository --skip-migration])
    generate(%w[model catalogo tag --skip-repository --skip-migration])
  end

  def generate_product_schemas
    %w[product product_input product_filter].each { generate(["schema", PROJECT, _1, "--skip-tests"]) }
    @out = StringIO.new
  end

  def action_lines
    {
      "index" => [%(  get "/products"), "  returns [Catalogo::ProductSchema]"],
      "show" => [%(  get "/products/:id"), "  returns Catalogo::ProductSchema"],
      "create" => [%(  post "/products"), "  body Catalogo::ProductInputSchema", "  returns Catalogo::ProductSchema"],
      "update" => [%(  patch "/products/:id"), "  body Catalogo::ProductInputSchema", "  returns Catalogo::ProductSchema"],
      "search" => [%(  query "/products/search"), "  body Catalogo::ProductFilterSchema",
                   "  returns [Catalogo::ProductSchema]"]
    }
  end

  def create_solution(root)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION_NAME], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION_NAME)
    [PROJECT, OTHER_PROJECT].each do |name|
      Boto::CLI::Commands::Add.new(["webapi", name], cwd: dir, **quiet).call
    end
    dir
  end

  def generate(argv, clock: Time, env: {})
    Boto::CLI::Commands::Generate.new(argv, out: @out, err: @err, cwd: @dir, clock: clock, env: env).call
  end

  def clock_at(time) = FixedClock.new(time)

  def boot_project
    Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new).tap do
      _1.load(PROJECT)
    end
  end

  # Loads the generated test as the project would and runs its test methods here, returning their results.
  def run_generated_test(relative)
    class_name = read(relative)[/^class (\S+) < Minitest::Test/, 1]
    unload_test_class(class_name)
    load File.join(@dir, relative)
    klass = Object.const_get(class_name)
    results = klass.runnable_methods.map { klass.new(_1).run }
    Minitest::Runnable.runnables.delete(klass)
    results
  end

  # A test class loaded again keeps the methods of its previous load, so it is removed first.
  def unload_test_class(class_name)
    owner_name, _, name = class_name.rpartition("::")
    owner = Object.const_get(owner_name)
    owner.send(:remove_const, name) if owner.const_defined?(name, false)
  end

  def add_library(name)
    Boto::CLI::Commands::Add.new(["library", name], cwd: @dir, out: @out, err: @err).call
  end

  def runner
    Boto::CLI::Runner.new(out: @out, err: @err, cwd: @dir)
  end

  def use_botofile(source)
    File.write(File.join(@dir, "Botofile"), source)
  end

  def read(relative)
    File.read(File.join(@dir, relative))
  end
end
