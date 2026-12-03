# frozen_string_literal: true

require "test_helper"
require "boto/database"
require "fileutils"
require "stringio"
require "support/fake_template_gem"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::GenerateCommandTest < Minitest::Test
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
  SCHEMA_PATH = "apps/catalogo/schemas/product_schema.rb"
  SCHEMA_TEST_PATH = "apps/catalogo/test/schemas/product_schema_test.rb"
  MODEL_PATH = "apps/catalogo/models/product.rb"
  MODEL_TEST_PATH = "apps/catalogo/test/models/product_test.rb"
  ENDPOINT_PATH = "apps/catalogo/endpoints/products/show.rb"
  ENDPOINT_TEST_PATH = "apps/catalogo/test/endpoints/products/show_test.rb"
  CREATE_ENDPOINT_PATH = "apps/catalogo/endpoints/products/create.rb"
  CREATE_ENDPOINT_TEST_PATH = "apps/catalogo/test/endpoints/products/create_test.rb"
  SEARCH_ENDPOINT_TEST_PATH = "apps/catalogo/test/endpoints/products/search_test.rb"
  OPERATION_PATH = "apps/catalogo/operations/create_product.rb"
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

  def test_boto_project_is_the_project_when_it_is_left_out
    generate(%w[model order total:decimal{10,2}], env: { "BOTO_PROJECT" => PROJECT })

    assert_path_exists File.join(@dir, "apps/catalogo/models/order.rb")
    refute_path_exists File.join(@dir, "apps/pedidos/models/order.rb")
  end

  def test_project_argument_wins_over_boto_project
    generate(%w[schema pedidos product id:integer], env: { "BOTO_PROJECT" => PROJECT })

    assert_path_exists File.join(@dir, "apps/pedidos/schemas/product_schema.rb")
    refute_path_exists File.join(@dir, "apps/catalogo/schemas/product_schema.rb")
  end

  def test_unknown_boto_project_is_an_error
    error = assert_raises(Boto::CLI::Error) do
      generate(%w[schema product id:integer], env: { "BOTO_PROJECT" => "nope" })
    end

    assert_equal %(unknown project "nope" (from BOTO_PROJECT)), error.message
  end

  def test_missing_project_without_boto_project_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema product id:integer]) }

    assert_equal %(unknown project "product"), error.message
  end

  def test_schema_writes_the_source_and_its_test_in_order
    generate(%w[schema catalogo product id:integer name:string tags:[string] available_on:date?])

    assert_equal "create #{SCHEMA_PATH}\ncreate #{SCHEMA_TEST_PATH}\n", @out.string
    assert_equal <<~RUBY, read(SCHEMA_PATH)
      # frozen_string_literal: true

      class Catalogo::ProductSchema < Boto::Schema
        field :id, Integer
        field :name, String
        field :tags, [String]
        field :available_on, Date, required: false
      end
    RUBY
  end

  def test_schema_test_has_flunk_placeholders
    generate(%w[schema catalogo product id:integer])

    assert_equal <<~RUBY, read(SCHEMA_TEST_PATH)
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::ProductSchemaTest < Minitest::Test
        def test_coerces_a_valid_input
          flunk "write a valid input for Catalogo::ProductSchema.coerce and assert the result"
        end

        def test_rejects_an_invalid_input
          flunk "assert_raises(Boto::Types::Invalid) { Catalogo::ProductSchema.coerce(...) } with an invalid input"
        end
      end
    RUBY
  end

  def test_schema_without_fields_has_an_example_comment
    generate(%w[schema catalogo product])

    assert_equal <<~RUBY, read(SCHEMA_PATH)
      # frozen_string_literal: true

      class Catalogo::ProductSchema < Boto::Schema
        # field :name, String
      end
    RUBY
  end

  def test_schema_name_with_folder_goes_to_a_nested_constant
    generate(%w[schema catalogo orders/item])

    assert_includes @out.string, "create apps/catalogo/schemas/orders/item_schema.rb\n"
    assert_includes read("apps/catalogo/schemas/orders/item_schema.rb"), "class Catalogo::Orders::ItemSchema < Boto::Schema"
    assert_includes read("apps/catalogo/test/schemas/orders/item_schema_test.rb"), "class Catalogo::Orders::ItemSchemaTest"
  end

  def test_model_writes_the_model_its_test_repository_and_migration
    generate(%w[model catalogo product name:string{120} price:decimal{10,2}], clock: clock_at(CLOCK_TIME))

    assert_equal <<~OUT, @out.string
      create #{MODEL_PATH}
      create #{MODEL_TEST_PATH}
      create apps/catalogo/repositories/product_repository.rb
      create apps/catalogo/test/repositories/product_repository_test.rb
      create #{PRODUCT_MIGRATION_PATH}
      model Catalogo::Product  table products  id: integer
    OUT
    assert_equal <<~RUBY, read(MODEL_PATH)
      # frozen_string_literal: true

      class Catalogo::Product < Boto::Model
        field :name, String, max: 120
        field :price, BigDecimal, precision: 10, scale: 2
      end
    RUBY
    assert_equal <<~RUBY, read(MODEL_TEST_PATH)
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::ProductTest < Minitest::Test
        def valid_attributes
          {
            name: "x",
            price: BigDecimal("1.5"),
          }
        end

        def test_builds_with_valid_attributes
          model = Catalogo::Product.new(**valid_attributes)

          assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
        end

        def test_requires_name
          assert_raises(Boto::Model::Invalid) { Catalogo::Product.new(**valid_attributes.except(:name)) }
        end

        def test_requires_price
          assert_raises(Boto::Model::Invalid) { Catalogo::Product.new(**valid_attributes.except(:price)) }
        end

        def test_name_rejects_more_than_120_characters
          assert_raises(Boto::Model::Invalid) { Catalogo::Product.new(**valid_attributes.merge(name: "x" * 121)) }
        end

        def test_price_rejects_a_string
          assert_raises(Boto::Model::Invalid) { Catalogo::Product.new(**valid_attributes.merge(price: "1")) }
        end
      end
    RUBY
  end

  def test_model_maps_every_type_and_optional_marker
    generate(%w[model catalogo product name:string description:text? stock:integer? popularity:bigint?
                weight:float? active:boolean? released_on:date? published_at:time? metadata:json? external_id:uuid?
                price:decimal{10,2}], clock: clock_at(CLOCK_TIME))

    model = read(MODEL_PATH)
    assert_includes model, "  field :description, String, required: false, text: true\n"
    assert_includes model, "  field :stock, Integer, required: false\n"
    assert_includes model, "  field :popularity, Integer, required: false\n"
    assert_includes model, "  field :weight, Float, required: false\n"
    assert_includes model, "  field :active, Boto::Boolean, required: false\n"
    assert_includes model, "  field :released_on, Date, required: false\n"
    assert_includes model, "  field :published_at, Time, required: false\n"
    assert_includes model, "  field :metadata, Boto::Json, required: false\n"
    assert_includes model, "  field :external_id, Boto::Uuid, required: false\n"
    migration = read(PRODUCT_MIGRATION_PATH)
    assert_includes migration, "    t.text :description\n"
    assert_includes migration, "    t.bigint :popularity\n"
    assert_includes migration, "    t.json :metadata\n"
    assert_includes migration, "    t.uuid :external_id\n"
    assert_includes migration, "    t.decimal :price, null: false, precision: 10, scale: 2\n"
  end

  def test_model_without_fields_is_an_empty_model
    generate(%w[model catalogo orders/item --skip-repository --skip-migration])

    assert_includes read("apps/catalogo/models/orders/item.rb"), "class Catalogo::Orders::Item < Boto::Model\nend\n"
  end

  def test_model_references_an_existing_model_and_points_back_with_a_note
    generate(%w[model catalogo category name:string{80}], clock: clock_at(CLOCK_TIME))
    @out = StringIO.new
    generate(%w[model catalogo product name:string{120} category:references], clock: clock_at(CLOCK_TIME + 1))

    assert_equal <<~OUT, @out.string
      create #{MODEL_PATH}
      create #{MODEL_TEST_PATH}
      create apps/catalogo/repositories/product_repository.rb
      create apps/catalogo/test/repositories/product_repository_test.rb
      create #{PRODUCT_MIGRATION_NEXT_PATH}
      model Catalogo::Product  table products  id: integer  belongs_to: category
      note: add has_many :products to Catalogo::Category if you need it
    OUT
    assert_includes read(MODEL_PATH), "  belongs_to :category\n"
    assert_includes read(PRODUCT_MIGRATION_NEXT_PATH), "    t.references :category\n"
  end

  def test_optional_references_is_a_belongs_to_that_is_not_required
    generate(%w[model catalogo category name:string{80} --skip-repository --skip-migration])
    generate(%w[model catalogo product category:references? --skip-repository --skip-migration])

    assert_includes read(MODEL_PATH), "  belongs_to :category, required: false\n"
  end

  def test_references_without_its_model_is_refused_before_anything_is_written
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product category:references]) }

    assert_equal %(unknown model "category" for category:references (generate category first)), error.message
    refute File.exist?(File.join(@dir, MODEL_PATH))
    assert_empty @out.string
  end

  def test_model_without_boto_rb_data_writes_only_the_model_and_its_test
    gemfile = read("apps/catalogo/Gemfile")
    File.write(File.join(@dir, "apps/catalogo/Gemfile"), gemfile.lines.reject { _1.include?("boto-rb-data") }.join)

    generate(%w[model catalogo product name:string], clock: clock_at(CLOCK_TIME))

    assert_equal "create #{MODEL_PATH}\ncreate #{MODEL_TEST_PATH}\n" \
                 'skip repository and migration: boto-rb-data is not in the Gemfile ' \
                 '(add gem "boto-rb-data" and run bundle install)' + "\n", @out.string
    refute File.exist?(File.join(@dir, "apps/catalogo/repositories/product_repository.rb"))
    refute File.exist?(File.join(@dir, PRODUCT_MIGRATION_PATH))
  end

  def test_skip_repository_and_skip_migration_write_only_the_model
    generate(%w[model catalogo product name:string --skip-repository --skip-migration], clock: clock_at(CLOCK_TIME))

    assert_equal "create #{MODEL_PATH}\ncreate #{MODEL_TEST_PATH}\nmodel Catalogo::Product  table products  id: integer\n",
                 @out.string
    refute File.exist?(File.join(@dir, "apps/catalogo/repositories/product_repository.rb"))
    refute File.exist?(File.join(@dir, "apps/catalogo/db/migrations"))
  end

  def test_force_rewrites_the_model_and_repository_and_always_adds_a_migration
    generate(%w[model catalogo product name:string{120}], clock: clock_at(CLOCK_TIME))
    generate(%w[model catalogo product name:string{50} --force], clock: clock_at(CLOCK_TIME + 1))

    assert_includes read(MODEL_PATH), "  field :name, String, max: 50\n"
    assert File.exist?(File.join(@dir, PRODUCT_MIGRATION_PATH))
    assert File.exist?(File.join(@dir, PRODUCT_MIGRATION_NEXT_PATH))
  end

  def test_existing_model_is_refused_without_force
    generate(%w[model catalogo product name:string{120}], clock: clock_at(CLOCK_TIME))
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product name:string], clock: clock_at(CLOCK_TIME + 1)) }

    assert_equal "#{MODEL_PATH} already exists (use --force to overwrite)", error.message
  end

  def test_model_refuses_lists_and_schemas
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product tags:[string]]) }

    assert_equal %(model field "tags" must be a scalar type or references), error.message
    refute File.exist?(File.join(@dir, MODEL_PATH))
  end

  def test_schema_refuses_references
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product category:references]) }

    assert_equal "references only applies to model", error.message
  end

  def test_no_id_leaves_the_model_to_discover_the_table_without_id
    generate(%w[model catalogo product price:integer --no-id], clock: clock_at(CLOCK_TIME))

    assert_includes @out.string, "model Catalogo::Product  table products  id: none\n"
    assert_equal <<~RUBY, read(MODEL_PATH)
      # frozen_string_literal: true

      class Catalogo::Product < Boto::Model
        field :price, Integer
      end
    RUBY
    assert_equal <<~RUBY, read(PRODUCT_MIGRATION_PATH)
      # frozen_string_literal: true

      Boto::Migration.define do
        create_table :products, id: false do |t|
          t.integer :price, null: false
        end
      end
    RUBY
  end

  def test_no_timestamps_leaves_the_model_to_discover_the_table_without_timestamps
    generate(%w[model catalogo product price:integer --no-timestamps], clock: clock_at(CLOCK_TIME))

    assert_equal <<~RUBY, read(MODEL_PATH)
      # frozen_string_literal: true

      class Catalogo::Product < Boto::Model
        field :price, Integer
      end
    RUBY
    assert_includes read(PRODUCT_MIGRATION_PATH), "  create_table :products, timestamps: false do |t|\n"
  end

  def test_no_id_and_no_timestamps_keep_the_table_shape_in_the_migration_only
    generate(%w[model catalogo product_tag price:integer --no-id --no-timestamps],
             clock: clock_at(CLOCK_TIME))

    assert_equal <<~RUBY, read("apps/catalogo/models/product_tag.rb")
      # frozen_string_literal: true

      class Catalogo::ProductTag < Boto::Model
        field :price, Integer
      end
    RUBY
    assert_includes read("apps/catalogo/db/migrations/20261127130509_create_product_tags.rb"),
                    "  create_table :product_tags, id: false, timestamps: false do |t|\n"
  end

  def test_no_id_and_no_timestamps_write_no_declaration_to_the_model
    generate(%w[model catalogo product_tag price:integer --no-id --no-timestamps],
             clock: clock_at(CLOCK_TIME))

    model = read("apps/catalogo/models/product_tag.rb")
    refute_includes model, "id false"
    refute_includes model, "timestamps false"
  end

  def test_no_id_with_two_references_makes_them_the_primary_key
    generate_product_and_tag
    generate(%w[model catalogo product_tag product:references tag:references --no-id],
             clock: clock_at(CLOCK_TIME))

    assert_equal <<~RUBY, read("apps/catalogo/models/product_tag.rb")
      # frozen_string_literal: true

      class Catalogo::ProductTag < Boto::Model
        belongs_to :product
        belongs_to :tag
      end
    RUBY
    assert_equal <<~RUBY, read("apps/catalogo/db/migrations/20261127130509_create_product_tags.rb")
      # frozen_string_literal: true

      Boto::Migration.define do
        create_table :product_tags, id: false do |t|
          t.references :product
          t.references :tag
          t.primary_key [:product_id, :tag_id]
        end
      end
    RUBY
  end

  def test_no_id_with_one_reference_has_no_primary_key
    generate_product_and_tag
    generate(%w[model catalogo product_tag product:references --no-id --skip-repository], clock: clock_at(CLOCK_TIME))

    refute_includes read("apps/catalogo/db/migrations/20261127130509_create_product_tags.rb"), "primary_key"
  end

  def test_two_references_with_id_have_no_composite_primary_key
    generate_product_and_tag
    generate(%w[model catalogo product_tag product:references tag:references --skip-repository],
             clock: clock_at(CLOCK_TIME))

    refute_includes read("apps/catalogo/db/migrations/20261127130509_create_product_tags.rb"), "primary_key"
  end

  def test_no_id_and_no_timestamps_only_apply_to_model
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product --no-id]) }
    assert_equal "--no-id only applies to model", error.message

    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product --no-timestamps]) }
    assert_equal "--no-timestamps only applies to model", error.message
  end

  def test_no_id_join_table_with_two_references_applies_to_a_sqlite_database
    generate(%w[model catalogo product price:integer], clock: clock_at(CLOCK_TIME))
    generate(%w[model catalogo tag price:integer], clock: clock_at(CLOCK_TIME + 1))
    generate(%w[model catalogo product_tag product:references tag:references --no-id --skip-repository],
             clock: clock_at(CLOCK_TIME + 2))
    db = Sequel.sqlite

    applied = Boto::Database::Migrator.new(db, File.join(@dir, "apps/catalogo/db/migrations")).migrate

    assert_equal %w[20261127130509_create_products.rb 20261127130510_create_tags.rb 20261127130511_create_product_tags.rb],
                 applied
    assert_equal %i[product_id tag_id], db.schema(:product_tags).select { _2[:primary_key] }.map(&:first)
  ensure
    db&.disconnect
  end

  def test_skip_options_only_apply_to_model
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product --skip-migration]) }

    assert_equal "--skip-repository and --skip-migration only apply to model", error.message
  end

  def test_generated_model_test_passes_against_the_generated_model
    generate(%w[model catalogo category name:string{80} --skip-repository --skip-migration])
    generate(["model", PROJECT, "product", *ALL_TYPE_FIELDS, "--skip-repository", "--skip-migration"])
    boot = boot_project

    results = run_generated_test(MODEL_TEST_PATH)

    assert_operator results.size, :>=, 5
    assert_empty results.reject(&:passed?).map { [_1.name, _1.failures.map(&:message)] }
  ensure
    boot&.shutdown
  end

  def test_generated_migrations_apply_to_a_sqlite_database
    generate(%w[model catalogo category name:string{80}], clock: clock_at(CLOCK_TIME))
    generate(["model", PROJECT, "product", *ALL_TYPE_FIELDS], clock: clock_at(CLOCK_TIME + 1))
    db = Sequel.sqlite

    applied = Boto::Database::Migrator.new(db, File.join(@dir, "apps/catalogo/db/migrations")).migrate

    assert_equal %w[20261127130509_create_categories.rb 20261127130510_create_products.rb], applied
    assert_equal %i[category_id created_at description external_id id metadata name popularity price released_on
                    published_at stock updated_at weight active].sort,
                 db.schema(:products).map(&:first).sort
  ensure
    db&.disconnect
  end

  def test_repository_table_is_the_plural_that_references_use
    generate(%w[repository catalogo category --skip-tests])

    assert_includes read("apps/catalogo/repositories/category_repository.rb"), "  table :categories\n"
  end

  def test_endpoint_id_is_a_uuid_when_the_resource_has_a_model_and_the_project_uses_uuid_ids
    use_botofile(UUID_BOTOFILE)
    generate(%w[model catalogo product --skip-tests --skip-repository --skip-migration])
    generate(%w[endpoint catalogo products/show get /products/:id --skip-tests])

    assert_includes read(ENDPOINT_PATH), "  param :id, Boto::Uuid\n"
  end

  def test_endpoint_id_stays_an_integer_without_a_model
    use_botofile(UUID_BOTOFILE)
    generate(%w[endpoint catalogo products/show get /products/:id --skip-tests])

    assert_includes read(ENDPOINT_PATH), "  param :id, Integer\n"
  end

  def test_skip_tests_writes_only_the_source
    generate(%w[schema catalogo product --skip-tests])

    assert_equal "create #{SCHEMA_PATH}\n", @out.string
    refute File.exist?(File.join(@dir, SCHEMA_TEST_PATH))
  end

  def test_botofile_generators_tests_false_skips_tests_of_every_project
    use_botofile(<<~BOTOFILE)
      solution "shop"

      generators tests: false

      project "catalogo", template: :webapi
      project "pedidos", template: :webapi
    BOTOFILE

    generate(%w[schema catalogo product])

    refute File.exist?(File.join(@dir, SCHEMA_TEST_PATH))
  end

  def test_project_generators_tests_true_overrides_the_solution_default
    use_botofile(<<~BOTOFILE)
      solution "shop"

      generators tests: false

      project "catalogo", template: :webapi
      project "pedidos", template: :webapi, generators: { tests: true }
    BOTOFILE

    generate(%w[schema pedidos product])

    assert File.exist?(File.join(@dir, "apps/pedidos/test/schemas/product_schema_test.rb"))
  end

  def test_existing_file_is_refused_before_anything_is_written
    generate(%w[schema catalogo product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product]) }

    assert_equal "#{SCHEMA_PATH} already exists (use --force to overwrite)", error.message
    refute File.exist?(File.join(@dir, SCHEMA_TEST_PATH))
  end

  def test_force_overwrites_existing_files
    generate(%w[schema catalogo product id:integer])
    generate(%w[schema catalogo product name:string --force])

    assert_includes read(SCHEMA_PATH), "field :name, String"
    refute_includes read(SCHEMA_PATH), "field :id"
  end

  def test_unknown_project_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema nope product]) }

    assert_equal %(unknown project "nope"), error.message
  end

  def test_unknown_generator_lists_the_available_ones
    error = assert_raises(Boto::CLI::Error) { generate(%w[widget catalogo show]) }

    assert_equal %(unknown generator "widget" (available: schema, model, endpoint, operation, repository, migration)), error.message
  end

  def test_no_id_without_a_repository_keeps_the_declarations_in_the_model
    generate(%w[model catalogo label name:string --no-id --no-timestamps --skip-repository])

    model = File.read(File.join(@dir, "apps", "catalogo", "models", "label.rb"))
    assert_includes model, "  id false\n  timestamps false\n"
  end

  def test_a_field_expanded_by_the_shell_says_to_quote_it
    error = assert_raises(Boto::CLI::Error) do
      generate(%w[schema catalogo product price:decimal10 price:decimal2])
    end

    assert_includes error.message, "quote the field, as in 'price:decimal{10,2}'"
  end

  def test_unknown_field_type_is_refused_before_anything_is_written
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product price:money]) }

    assert_equal %(unknown type "money" for field "price" (use string, text, integer, bigint, float, decimal, boolean, date, time, json, uuid, [type] or the name of a schema in schemas/)), error.message
    refute File.exist?(File.join(@dir, SCHEMA_PATH))
  end

  def test_field_referencing_an_existing_schema_is_accepted
    generate(%w[schema catalogo category --skip-tests])
    generate(%w[schema catalogo product category:category categories:[category]])

    assert_includes read(SCHEMA_PATH), "field :category, Catalogo::CategorySchema"
    assert_includes read(SCHEMA_PATH), "field :categories, [Catalogo::CategorySchema]"
  end

  def test_endpoint_writes_the_route_with_its_typed_path_param_and_schema
    generate(%w[schema catalogo product --skip-tests])
    generate(%w[endpoint catalogo products/show get /products/:id id:integer --returns product])

    assert_equal <<~RUBY, read(ENDPOINT_PATH)
      # frozen_string_literal: true

      class Catalogo::Products::Show < Boto::Endpoint
        get "/products/:id"
        param :id, Integer
        returns Catalogo::ProductSchema

        def call(id:)
          raise NotImplementedError, "Catalogo::Products::Show#call"
        end
      end
    RUBY
  end

  def test_endpoint_path_param_defaults_to_integer_for_id_and_foreign_keys
    generate(%w[endpoint catalogo shops/products/show get /shops/:shop_id/products/:id])

    source = read("apps/catalogo/endpoints/shops/products/show.rb")
    assert_includes source, %(  param :shop_id, Integer\n)
    assert_includes source, %(  param :id, Integer\n)
  end

  def test_endpoint_path_param_defaults_to_string_otherwise
    generate(%w[endpoint catalogo products/show get /products/:slug])

    assert_includes read(ENDPOINT_PATH), %(  param :slug, String\n)
  end

  def test_endpoint_path_param_type_given_on_the_command_wins
    generate(%w[endpoint catalogo products/show get /products/:id id:string])

    assert_includes read(ENDPOINT_PATH), %(  param :id, String\n)
  end

  def test_endpoint_with_body_and_list_response
    generate(%w[schema catalogo product --skip-tests])
    generate(%w[schema catalogo create_product --skip-tests])
    generate(%w[endpoint catalogo products/create post /products --body create_product --returns [product]])

    assert_equal <<~RUBY, read(CREATE_ENDPOINT_PATH)
      # frozen_string_literal: true

      class Catalogo::Products::Create < Boto::Endpoint
        post "/products"
        body Catalogo::CreateProductSchema
        returns [Catalogo::ProductSchema]

        def call(body:)
          raise NotImplementedError, "Catalogo::Products::Create#call"
        end
      end
    RUBY
  end

  def test_endpoint_without_params_or_schemas_has_a_bare_call
    generate(%w[endpoint catalogo ping get /ping])

    assert_equal <<~RUBY, read("apps/catalogo/endpoints/ping.rb")
      # frozen_string_literal: true

      class Catalogo::Ping < Boto::Endpoint
        get "/ping"

        def call
          raise NotImplementedError, "Catalogo::Ping#call"
        end
      end
    RUBY
  end

  def test_endpoint_test_sends_the_bearer_token_when_auth_is_enabled
    generate(%w[endpoint catalogo products/show get /products/:id id:integer])

    assert_equal <<~RUBY, read(ENDPOINT_TEST_PATH)
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::Products::ShowTest < Minitest::Test
        def test_get_products_id
          response = Rack::MockRequest.new(APP).get("/products/1", "HTTP_AUTHORIZATION" => "Bearer test-token")
          flunk "assert the response of GET /products/:id (status \#{response.status})"
        end
      end
    RUBY
  end

  def test_endpoint_test_has_no_token_without_the_auth_plugin
    File.write(File.join(@dir, "apps/catalogo/config/plugins.rb"), "Boto::Plugin.configure do |plugin|\nend\n")

    generate(%w[endpoint catalogo ping get /ping])

    assert_includes read("apps/catalogo/test/endpoints/ping_test.rb"),
                    %(response = Rack::MockRequest.new(APP).get("/ping")\n)
  end

  def test_endpoint_test_sends_input_for_writing_and_query_verbs
    generate(%w[schema catalogo create_product --skip-tests])
    generate(%w[endpoint catalogo products/create post /products --body create_product])
    generate(%w[endpoint catalogo products/search query /products/search])

    assert_includes read(CREATE_ENDPOINT_TEST_PATH),
                    %(Rack::MockRequest.new(APP).post("/products", input: "{}", "CONTENT_TYPE" => "application/json", "HTTP_AUTHORIZATION" => "Bearer test-token"))
    assert_includes read(SEARCH_ENDPOINT_TEST_PATH),
                    %(Rack::MockRequest.new(APP).request("QUERY", "/products/search", input: "{}", "HTTP_AUTHORIZATION" => "Bearer test-token"))
  end

  def test_endpoint_refuses_an_unknown_body_schema_before_writing
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/create post /products --body prodcut]) }

    assert_equal %(unknown schema "prodcut" for --body (no schemas/prodcut_schema.rb in catalogo)), error.message
    refute File.exist?(File.join(@dir, CREATE_ENDPOINT_PATH))
    assert_empty @out.string
  end

  def test_endpoint_refuses_an_unknown_list_schema_for_returns_before_writing
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get /products/:id --returns [prodcut]]) }

    assert_equal %(unknown schema "prodcut" for --returns (no schemas/prodcut_schema.rb in catalogo)), error.message
    refute File.exist?(File.join(@dir, ENDPOINT_PATH))
    assert_empty @out.string
  end

  def test_operation_refuses_fields
    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product name:string]) }

    assert_equal "operation takes no fields", error.message
    refute File.exist?(File.join(@dir, OPERATION_PATH))
  end

  def test_body_and_returns_are_refused_outside_endpoints
    schema_error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product --body create_product]) }
    operation_error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product --returns product]) }

    assert_equal "--body and --returns only apply to endpoint", schema_error.message
    assert_equal "--body and --returns only apply to endpoint", operation_error.message
    refute File.exist?(File.join(@dir, SCHEMA_PATH))
    refute File.exist?(File.join(@dir, OPERATION_PATH))
  end

  def test_endpoint_refuses_an_unknown_verb
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show GET /products/:id]) }

    assert_equal %(unknown verb "GET" (available: get, post, put, patch, delete, query)), error.message
  end

  def test_endpoint_refuses_a_path_without_a_leading_slash
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get products/:id]) }

    assert_equal %(invalid path "products/:id" (start with / and use letters, digits, _ - / : .)), error.message
  end

  def test_endpoint_refuses_a_field_that_is_not_a_path_param
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get /products/:id price:float]) }

    assert_equal %(field "price" is not a path param of /products/:id), error.message
  end

  def test_endpoint_refuses_a_non_scalar_path_param
    generate(%w[schema catalogo product --skip-tests])
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get /products/:id id:product]) }

    assert_equal %(path param "id" must be a scalar type (string, text, integer, bigint, float, decimal, boolean, date, time, json, uuid)),
                 error.message
  end

  def test_endpoint_is_refused_for_a_library
    add_library("dominio")

    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint dominio products/show get /products/:id]) }

    assert_equal "endpoints are only generated for HTTP projects (dominio uses :library)", error.message
  end

  def test_endpoint_is_refused_for_a_non_http_gem_template
    template_gem = FakeTemplateGem.new
    template_gem.write_file("batch", ".keep", "")
    template_gem.declare("batch", http: false)
    template_gem.activate
    Boto::CLI::Commands::Add.new(["batch", "jobs"], cwd: @dir, out: @out, err: @err).call

    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint jobs products/show get /products/:id]) }

    assert_equal "endpoints are only generated for HTTP projects (jobs uses :batch)", error.message
  ensure
    template_gem&.cleanup
  end

  def test_operation_writes_the_module_and_its_test
    generate(%w[operation catalogo create_product])

    assert_equal "create #{OPERATION_PATH}\ncreate #{OPERATION_TEST_PATH}\n", @out.string
    assert_equal <<~RUBY, read(OPERATION_PATH)
      # frozen_string_literal: true

      class Catalogo::CreateProduct < Boto::Operation
        def call
          raise NotImplementedError, "Catalogo::CreateProduct#call"
        end
      end
    RUBY
    assert_equal <<~RUBY, read(OPERATION_TEST_PATH)
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::CreateProductTest < Minitest::Test
        def test_call
          flunk "call Catalogo::CreateProduct.call(input) and assert result.success? and result.value"
        end
      end
    RUBY
  end

  def test_operation_refuses_a_name_with_a_folder
    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo products/create]) }

    assert_equal "operation names are verbs without folders, e.g. create_product", error.message
    assert_empty @out.string
  end

  def test_operation_is_allowed_in_a_library
    add_library("dominio")

    generate(%w[operation dominio create_product --skip-tests])

    assert File.exist?(File.join(@dir, "libs/dominio/operations/create_product.rb"))
  end

  def test_operation_is_refused_when_a_model_has_the_same_constant
    generate(%w[model catalogo create_product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product]) }

    assert_equal "Catalogo::CreateProduct already exists in apps/catalogo/models/create_product.rb", error.message
    refute File.exist?(File.join(@dir, OPERATION_PATH))
  end

  def test_operation_is_refused_when_a_repository_has_the_same_constant
    path = "apps/catalogo/repositories/thing_repository.rb"
    FileUtils.mkdir_p(File.dirname(File.join(@dir, path)))
    File.write(File.join(@dir, path), "class Catalogo::ThingRepository; end\n")

    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo thing_repository]) }

    assert_equal "Catalogo::ThingRepository already exists in #{path}", error.message
    refute File.exist?(File.join(@dir, "apps/catalogo/operations/thing_repository.rb"))
  end

  def test_endpoint_is_refused_when_an_operation_has_the_same_constant
    generate(%w[operation catalogo create_product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo create_product get /x]) }

    assert_equal "Catalogo::CreateProduct already exists in apps/catalogo/operations/create_product.rb", error.message
  end

  def test_force_replaces_the_operation_but_not_a_clash_in_another_folder
    generate(%w[operation catalogo create_product --skip-tests])
    generate(%w[operation catalogo create_product --force])
    File.delete(File.join(@dir, OPERATION_PATH))
    generate(%w[model catalogo create_product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product --force]) }

    assert_equal "Catalogo::CreateProduct already exists in apps/catalogo/models/create_product.rb", error.message
  end

  def test_generated_endpoint_and_operation_load_with_the_project
    generate(%w[schema catalogo product id:integer --skip-tests])
    generate(%w[operation catalogo create_product --skip-tests])
    generate(%w[endpoint catalogo products/show get /products/:id id:integer --returns product --skip-tests])
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new)

    app = boot.app(PROJECT, env_name: "development")

    assert_includes app.endpoints, Catalogo::Products::Show
  ensure
    boot&.shutdown
  end

  def test_missing_arguments_show_usage
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo]) }

    assert_equal Boto::CLI::Commands::Generate::USAGE, error.message
  end

  def test_invalid_field_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product price]) }

    assert_equal %(invalid field "price" (use name:type, e.g. price:float)), error.message
  end

  def test_invalid_name_is_an_error_and_writes_nothing
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo ../x]) }

    assert_equal %(invalid name "../x" (use lowercase snake_case, folders with /)), error.message
    assert_empty @out.string
  end

  def test_runner_resolves_the_g_alias
    assert_equal 0, runner.run(%w[g schema catalogo product --skip-tests])

    assert_equal "create #{SCHEMA_PATH}\n", @out.string
    assert File.exist?(File.join(@dir, SCHEMA_PATH))
  end

  def test_help_lists_generate_and_describes_the_alias
    assert_equal 0, runner.run(%w[help])
    assert_match(/^  generate\s+Generate a schema/, @out.string)

    @out = StringIO.new
    assert_equal 0, runner.run(%w[help g])
    assert_equal "#{Boto::CLI::Commands::Generate.help}\n", @out.string
  end

  def test_generated_files_load_with_the_project
    generate(%w[schema catalogo product id:integer available_on:date?])
    generate(%w[model catalogo product name:string{120} --skip-repository --skip-migration])
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new)

    boot.load(PROJECT)

    assert_equal Boto::Schema, Catalogo::ProductSchema.superclass
    # load prepares the models only; the app compiles them after its plugins start.
    assert_equal %i[id name created_at updated_at], Catalogo::Product.compile!.field_names
  ensure
    boot&.shutdown
  end

  def test_generated_operation_loads_with_the_project_and_is_not_implemented_yet
    generate(%w[operation catalogo create_product --skip-tests])
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new)

    boot.load(PROJECT)

    assert_equal Boto::Operation, Catalogo::CreateProduct.superclass
    assert_raises(NotImplementedError) { Catalogo::CreateProduct.call }
    assert_raises(NoMethodError) { Catalogo::CreateProduct.new }
  ensure
    boot&.shutdown
  end

  def test_migration_is_timestamped_with_the_clock_and_has_no_test
    generate(%w[migration catalogo create_products], clock: FixedClock.new(Time.utc(2026, 11, 27, 13, 5, 9)))

    assert_equal "create #{PRODUCT_MIGRATION_PATH}\n", @out.string
    assert_equal <<~RUBY, read(PRODUCT_MIGRATION_PATH)
      # frozen_string_literal: true

      Boto::Migration.define do
        # create_table :products do |t|
        #   t.string :name, null: false, size: 120
        # end
      end
    RUBY
    refute File.exist?(File.join(@dir, "apps/catalogo/test/db"))
  end

  def test_migration_name_with_a_folder_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[migration catalogo products/create], clock: FixedClock.new(Time.now)) }

    assert_equal %(invalid migration name "products/create" (use lowercase snake_case, e.g. create_products)), error.message
  end

  def test_repository_writes_the_source_and_its_test
    generate(%w[repository catalogo product])

    assert_equal "create apps/catalogo/repositories/product_repository.rb\n" \
                 "create apps/catalogo/test/repositories/product_repository_test.rb\n", @out.string
    assert_equal <<~RUBY, read("apps/catalogo/repositories/product_repository.rb")
      # frozen_string_literal: true

      class Catalogo::ProductRepository < Boto::Repository
        entity Catalogo::Product
        table :products
      end
    RUBY
    assert_equal <<~RUBY, read("apps/catalogo/test/repositories/product_repository_test.rb")
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::ProductRepositoryTest < Minitest::Test
        def test_create_and_find
          flunk "inside Catalogo::ProductRepository.transaction(rollback: :always) { ... }, create a record and assert it is found"
        end
      end
    RUBY
  end

  def test_repository_table_option_overrides_the_plural
    generate(%w[repository catalogo product --table items --skip-tests])

    assert_includes read("apps/catalogo/repositories/product_repository.rb"), "  table :items\n"
  end

  def test_repository_table_defaults_to_the_plural_of_the_last_segment
    generate(%w[repository catalogo shop/line --skip-tests])

    assert_includes read("apps/catalogo/repositories/shop/line_repository.rb"), "  table :lines\n"
  end

  def test_repository_name_with_the_suffix_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product_repository]) }

    assert_equal "repository names are entity names, so write product instead of product_repository", error.message
  end

  def test_repository_invalid_table_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product --table Items]) }

    assert_equal %(invalid table "Items" (use lowercase snake_case)), error.message
    refute File.exist?(File.join(@dir, "apps/catalogo/repositories/product_repository.rb"))
  end

  def test_table_option_only_applies_to_repository
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product --table items]) }

    assert_equal "--table only applies to repository", error.message
  end

  def test_repository_is_refused_when_another_folder_has_the_same_file
    path = "apps/catalogo/operations/product_repository.rb"
    FileUtils.mkdir_p(File.dirname(File.join(@dir, path)))
    File.write(File.join(@dir, path), "class Catalogo::ProductRepository; end\n")

    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product]) }

    assert_equal "Catalogo::ProductRepository already exists in #{path}", error.message
  end

  def test_each_action_derives_its_verb_route_and_schemas
    generate_product_schemas
    action_lines.each do |action, lines|
      generate(["endpoint", PROJECT, "products/#{action}", "--skip-tests"])

      source = read("apps/catalogo/endpoints/products/#{action}.rb")
      lines.each { assert_includes source, "#{_1}\n", "#{action} should have #{_1}" }
    end
  end

  def test_destroy_has_neither_body_nor_returns
    generate_product_schemas
    generate(%w[endpoint catalogo products/destroy --skip-tests])

    refute_match(/^  (body|returns) /, read("apps/catalogo/endpoints/products/destroy.rb"))
    assert_equal "create apps/catalogo/endpoints/products/destroy.rb\nendpoint DELETE /products/:id\n", @out.string
  end

  def test_missing_schemas_are_left_out_with_a_notice
    generate(%w[endpoint catalogo products/create --skip-tests])

    refute_match(/^  (body|returns) /, read("apps/catalogo/endpoints/products/create.rb"))
    assert_includes @out.string, "skip --body product_input (no schemas/product_input_schema.rb)\n"
    assert_includes @out.string, "skip --returns product (no schemas/product_schema.rb)\n"
    assert_includes @out.string, "endpoint POST /products\n"
  end

  def test_explicit_schema_option_wins_over_the_deduced_one
    generate_product_schemas
    generate(%w[schema catalogo other --skip-tests])
    generate(%w[endpoint catalogo products/show --returns other --skip-tests])

    assert_includes read("apps/catalogo/endpoints/products/show.rb"), "  returns Catalogo::OtherSchema\n"
    refute_includes @out.string, "skip"
  end

  def test_no_body_and_no_returns_switch_the_deduction_off
    generate_product_schemas
    generate(%w[endpoint catalogo products/create --no-body --no-returns --skip-tests])

    refute_match(/^  (body|returns) /, read(CREATE_ENDPOINT_PATH))
    assert_equal "create apps/catalogo/endpoints/products/create.rb\nendpoint POST /products\n", @out.string
  end

  def test_explicit_form_deduces_no_schemas
    generate_product_schemas
    generate(%w[endpoint catalogo products/show get /products/:id --skip-tests])

    refute_match(/^  (body|returns) /, read(ENDPOINT_PATH))
    assert_equal "create apps/catalogo/endpoints/products/show.rb\nendpoint GET /products/:id\n", @out.string
  end

  def test_convention_prints_the_summary_line_with_its_schemas
    generate_product_schemas
    generate(%w[endpoint catalogo products/update --skip-tests])

    assert_includes @out.string, "endpoint PATCH /products/:id  body: product_input  returns: product\n"
  end

  def test_unknown_action_without_a_verb_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/publish]) }

    assert_equal 'unknown action "publish" for products/publish; known actions: index, show, create, update, ' \
                 "destroy, search. Otherwise pass the verb and path: " \
                 "boto g endpoint catalogo products/publish post /products/publish", error.message
    refute File.exist?(File.join(@dir, "apps/catalogo/endpoints/products/publish.rb"))
  end

  def test_explicit_form_without_a_path_shows_the_endpoint_usage
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get]) }

    assert_equal Boto::CLI::Generators::EndpointBuilder::USAGE, error.message
  end

  def test_help_lists_the_endpoint_actions_and_examples
    help = Boto::CLI::Commands::Generate.help

    assert_includes help, "  index   GET     /products\n"
    assert_includes help, "  search  QUERY   /products/search\n"
    assert_includes help, "boto g endpoint catalogo products/show\n"
    assert_includes help, "boto g endpoint catalogo products/publish post /products/:id/publish"
    assert_includes help, "--no-returns"
  end

  def test_schema_in_a_version_folder_goes_to_its_schemas_folder
    generate(%w[schema catalogo v2/product name:string])

    assert_equal "create apps/catalogo/schemas/v2/product_schema.rb\ncreate apps/catalogo/test/schemas/v2/product_schema_test.rb\n",
                 @out.string
    assert_includes read("apps/catalogo/schemas/v2/product_schema.rb"), "class Catalogo::V2::ProductSchema < Boto::Schema\n"
  end

  def test_versioned_endpoint_declares_the_route_without_the_version
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    source = read("apps/catalogo/endpoints/v2/products/show.rb")
    assert_includes source, "class Catalogo::V2::Products::Show < Boto::Endpoint\n  get \"/products/:id\"\n"
    assert_equal "create apps/catalogo/endpoints/v2/products/show.rb\n" \
                 "skip --returns product (no schemas/v2/product_schema.rb or schemas/product_schema.rb)\n" \
                 "endpoint GET /v2/products/:id\n", @out.string
  end

  def test_explicit_route_repeating_the_version_folder_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo v2/products/show get /v2/products/:id]) }

    assert_equal "route /v2/products/:id already starts with /v2; the v2/ folder adds it, declare /products/:id",
                 error.message
  end

  def test_versioned_endpoint_test_requests_the_versioned_path
    generate(%w[endpoint catalogo v2/products/show])

    assert_includes read("apps/catalogo/test/endpoints/v2/products/show_test.rb"),
                    %(get("/v2/products/1", "HTTP_AUTHORIZATION" => "Bearer test-token"))
  end

  def test_versioned_endpoint_deduces_the_schema_from_its_version_folder_first
    generate_product_schemas
    generate(%w[schema catalogo v2/product --skip-tests])
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    assert_includes read("apps/catalogo/endpoints/v2/products/show.rb"), "  returns Catalogo::V2::ProductSchema\n"
    assert_includes @out.string, "endpoint GET /v2/products/:id  returns: v2/product\n"
  end

  def test_versioned_endpoint_falls_back_to_the_unversioned_schema
    generate_product_schemas
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    assert_includes read("apps/catalogo/endpoints/v2/products/show.rb"), "  returns Catalogo::ProductSchema\n"
  end

  def test_versioned_endpoint_notice_lists_both_schema_paths
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    assert_includes @out.string,
                    "skip --returns product (no schemas/v2/product_schema.rb or schemas/product_schema.rb)\n"
  end

  def test_explicit_schema_of_a_version_folder_is_accepted
    generate(%w[schema catalogo v2/product --skip-tests])
    generate(%w[endpoint catalogo products/show --returns v2/product --skip-tests])

    assert_includes read(ENDPOINT_PATH), "  returns Catalogo::V2::ProductSchema\n"
  end

  def test_model_goes_to_the_declared_folder_and_its_test_mirrors_it
    declare_paths(models: "domain/models")

    generate(%w[model catalogo order total:decimal{10,2}], clock: clock_at(CLOCK_TIME))

    assert_path_exists File.join(@dir, "apps/catalogo/domain/models/order.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/domain/models/order_test.rb")
    refute_path_exists File.join(@dir, "apps/catalogo/models/order.rb")
  end

  def test_schema_goes_to_the_declared_folder
    declare_paths(schemas: "contracts")

    generate(%w[schema catalogo product id:integer])

    assert_path_exists File.join(@dir, "apps/catalogo/contracts/product_schema.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/contracts/product_schema_test.rb")
  end

  def test_operation_goes_to_the_declared_folder
    declare_paths(operations: "use_cases")

    generate(%w[operation catalogo create_product])

    assert_path_exists File.join(@dir, "apps/catalogo/use_cases/create_product.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/use_cases/create_product_test.rb")
  end

  def test_endpoint_goes_to_the_declared_folder
    declare_paths(endpoints: "http/endpoints")

    generate(%w[endpoint catalogo products/index get /products --no-returns])

    assert_path_exists File.join(@dir, "apps/catalogo/http/endpoints/products/index.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/http/endpoints/products/index_test.rb")
  end

  def test_repository_goes_to_the_declared_folder_and_its_test_mirrors_it
    declare_paths(repositories: "infra/repositories")

    generate(%w[repository catalogo product])

    assert_path_exists File.join(@dir, "apps/catalogo/infra/repositories/product_repository.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/infra/repositories/product_repository_test.rb")
  end

  def test_migration_goes_to_the_declared_folder
    declare_paths(migrations: "infra/db/migrations")

    generate(%w[migration catalogo create_products], clock: clock_at(CLOCK_TIME))

    assert_path_exists File.join(@dir, "apps/catalogo/infra/db/migrations/20261127130509_create_products.rb")
    refute_path_exists File.join(@dir, PRODUCT_MIGRATION_PATH)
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
