# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateModelTest < Minitest::Test
  include GenerateCommandHelpers

  def test_model_writes_the_model_its_test_repository_and_migration
    generate(%w[model catalogo product name:string{120} price:decimal{10,2}], clock: clock_at(CLOCK_TIME))

    assert_equal <<~OUT, @out.string
      create #{MODEL_PATH}
      create #{MODEL_TEST_PATH}
      create apps/catalogo/src/repositories/product_repository.rb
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
            price: BigDecimal("1.5")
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
          assert_raises(Boto::Model::Invalid) { Catalogo::Product.new(**valid_attributes, name: "x" * 121) }
        end

        def test_price_rejects_a_string
          assert_raises(Boto::Model::Invalid) { Catalogo::Product.new(**valid_attributes, price: "1") }
        end
      end
    RUBY
  end

  def test_model_maps_every_type_and_optional_marker
    generate(%w[model catalogo product name:string description:text? stock:integer? popularity:bigint?
                weight:float? active:boolean? released_on:date? published_at:time? metadata:json? external_id:uuid?
                starts_at:local_time? price:decimal{10,2}], clock: clock_at(CLOCK_TIME))

    model = read(MODEL_PATH)
    assert_includes model, "  field :description, String, required: false, text: true\n"
    assert_includes model, "  field :stock, Integer, required: false\n"
    assert_includes model, "  field :popularity, Integer, required: false\n"
    assert_includes model, "  field :weight, Float, required: false\n"
    assert_includes model, "  field :active, Boto::Boolean, required: false\n"
    assert_includes model, "  field :released_on, Date, required: false\n"
    assert_includes model, "  field :published_at, Time, required: false\n"
    assert_includes model, "  field :starts_at, Boto::LocalTime, required: false\n"
    assert_includes model, "  field :metadata, Boto::Json, required: false\n"
    assert_includes model, "  field :external_id, Boto::Uuid, required: false\n"
    migration = read(PRODUCT_MIGRATION_PATH)
    assert_includes migration, "    t.time :starts_at\n"
    assert_includes migration, "    t.text :description\n"
    assert_includes migration, "    t.bigint :popularity\n"
    assert_includes migration, "    t.json :metadata\n"
    assert_includes migration, "    t.uuid :external_id\n"
    assert_includes migration, "    t.decimal :price, null: false, precision: 10, scale: 2\n"
  end

  def test_model_without_fields_is_an_empty_model
    generate(%w[model catalogo orders/item --skip-repository --skip-migration])

    assert_includes read("apps/catalogo/src/models/orders/item.rb"), "class Catalogo::Orders::Item < Boto::Model\nend\n"
  end

  def test_model_references_an_existing_model_and_points_back_with_a_note
    generate(%w[model catalogo category name:string{80}], clock: clock_at(CLOCK_TIME))
    @out = StringIO.new
    generate(%w[model catalogo product name:string{120} category:references], clock: clock_at(CLOCK_TIME + 1))

    assert_equal <<~OUT, @out.string
      create #{MODEL_PATH}
      create #{MODEL_TEST_PATH}
      create apps/catalogo/src/repositories/product_repository.rb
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
    refute_path_exists File.join(@dir, MODEL_PATH)
    assert_empty @out.string
  end

  def test_model_without_boto_rb_data_writes_only_the_model_and_its_test
    gemfile = read("apps/catalogo/Gemfile")
    File.write(File.join(@dir, "apps/catalogo/Gemfile"), gemfile.lines.reject { it.include?("boto-rb-data") }.join)

    generate(%w[model catalogo product name:string], clock: clock_at(CLOCK_TIME))

    assert_equal "create #{MODEL_PATH}\ncreate #{MODEL_TEST_PATH}\n" \
                 "skip repository and migration: boto-rb-data is not in the Gemfile " \
                 '(add gem "boto-rb-data" and run bundle install)' + "\n", @out.string
    refute_path_exists File.join(@dir, "apps/catalogo/src/repositories/product_repository.rb")
    refute_path_exists File.join(@dir, PRODUCT_MIGRATION_PATH)
  end

  def test_skip_repository_and_skip_migration_write_only_the_model
    generate(%w[model catalogo product name:string --skip-repository --skip-migration], clock: clock_at(CLOCK_TIME))

    assert_equal "create #{MODEL_PATH}\ncreate #{MODEL_TEST_PATH}\nmodel Catalogo::Product  table products  id: integer\n",
                 @out.string
    refute_path_exists File.join(@dir, "apps/catalogo/src/repositories/product_repository.rb")
    refute_path_exists File.join(@dir, "apps/catalogo/db/migrations")
  end

  def test_force_rewrites_the_model_and_repository_and_always_adds_a_migration
    generate(%w[model catalogo product name:string{120}], clock: clock_at(CLOCK_TIME))
    generate(%w[model catalogo product name:string{50} --force], clock: clock_at(CLOCK_TIME + 1))

    assert_includes read(MODEL_PATH), "  field :name, String, max: 50\n"
    assert_path_exists File.join(@dir, PRODUCT_MIGRATION_PATH)
    assert_path_exists File.join(@dir, PRODUCT_MIGRATION_NEXT_PATH)
  end

  def test_existing_model_is_refused_without_force
    generate(%w[model catalogo product name:string{120}], clock: clock_at(CLOCK_TIME))
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product name:string], clock: clock_at(CLOCK_TIME + 1)) }

    assert_equal "#{MODEL_PATH} already exists (use --force to overwrite)", error.message
  end

  def test_model_refuses_lists_and_schemas
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product tags:[string]]) }

    assert_equal %(model field "tags" must be a scalar type or references), error.message
    refute_path_exists File.join(@dir, MODEL_PATH)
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

  def test_local_time_example_in_the_generated_test_is_a_utc_time
    generate(%w[model catalogo event starts_at:local_time], clock: clock_at(CLOCK_TIME))

    assert_includes read("apps/catalogo/test/models/event_test.rb"), "starts_at: Time.utc(2026, 1, 1)"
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

    assert_equal <<~RUBY, read("apps/catalogo/src/models/product_tag.rb")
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

    model = read("apps/catalogo/src/models/product_tag.rb")
    refute_includes model, "id false"
    refute_includes model, "timestamps false"
  end

  def test_no_id_with_two_references_makes_them_the_primary_key
    generate_product_and_tag
    generate(%w[model catalogo product_tag product:references tag:references --no-id],
             clock: clock_at(CLOCK_TIME))

    assert_equal <<~RUBY, read("apps/catalogo/src/models/product_tag.rb")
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
          t.integer :product_id, null: false
          t.index :product_id
          t.integer :tag_id, null: false
          t.index :tag_id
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
    db = Boto::Orm.connect("sqlite::memory:")

    applied = Boto::Database::Migrator.new(db, File.join(@dir, "apps/catalogo/db/migrations")).migrate

    assert_equal %w[20261127130509_create_products.rb 20261127130510_create_tags.rb 20261127130511_create_product_tags.rb],
                 applied
    assert_equal %i[product_id tag_id], db.schema.columns(:product_tags).select(&:primary_key).map(&:name)
  ensure
    db&.disconnect
  end

  def test_skip_options_only_apply_to_model
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product --skip-migration]) }

    assert_equal "--skip-repository and --skip-migration only apply to model", error.message
  end

  def test_no_id_without_a_repository_keeps_the_declarations_in_the_model
    generate(%w[model catalogo label name:string --no-id --no-timestamps --skip-repository])

    model = File.read(File.join(@dir, "apps", "catalogo", "src", "models", "label.rb"))
    assert_includes model, "  id false\n  timestamps false\n"
  end

  def test_library_with_boto_rb_data_writes_only_the_model_and_its_test_with_a_note
    add_library("dominio")
    @out = StringIO.new
    File.write(File.join(@dir, "libs/dominio/Gemfile"), %(gem "boto-rb-data"\n), mode: "a")

    generate(%w[model dominio product name:string{120}], clock: clock_at(CLOCK_TIME))

    assert_equal <<~OUT, @out.string
      create libs/dominio/src/models/product.rb
      create libs/dominio/test/models/product_test.rb
      note: dominio is a library, so its models have no table. Store them in the
            project that owns the data:
              boto g repository <project> product --model dominio/product
    OUT
    refute_path_exists File.join(@dir, "libs/dominio/src/repositories/product_repository.rb")
    refute_path_exists File.join(@dir, "libs/dominio/db/migrations")
  end

  def test_library_note_names_the_http_project_that_references_it
    add_library("catalog")
    Boto::CLI::Commands::Add.new(%w[webapi sales --refs catalog], cwd: @dir, out: @out, err: @err).call
    @out = StringIO.new

    generate(%w[model catalog product name:string{120}], clock: clock_at(CLOCK_TIME))

    assert_equal <<~OUT, @out.string
      create libs/catalog/src/models/product.rb
      create libs/catalog/test/models/product_test.rb
      note: catalog is a library, so its models have no table. Store them in the
            project that owns the data:
              boto g repository sales product --model catalog/product
    OUT
  end

  def test_library_without_boto_rb_data_gets_the_same_note
    add_library("dominio")
    @out = StringIO.new

    generate(%w[model dominio product name:string{120}], clock: clock_at(CLOCK_TIME))

    assert_equal <<~OUT, @out.string
      create libs/dominio/src/models/product.rb
      create libs/dominio/test/models/product_test.rb
      note: dominio is a library, so its models have no table. Store them in the
            project that owns the data:
              boto g repository <project> product --model dominio/product
    OUT
  end
end
