# frozen_string_literal: true

require "test_helper"
require "bigdecimal"
require "date"

module ModelTestShop
  class Product < Boto::Model
    field :name, String, min: 1, max: 120
    field :price, BigDecimal, min: 0, precision: 10, scale: 2
    field :description, String, required: false, text: true
  end

  class Counter < Boto::Model
    field :count, Integer, min: 0, max: 10
  end

  class Tag < Boto::Model
    field :code, String, pattern: /\A[a-z]+\z/
    field :rank, Integer, enum: [1, 2, 3]
    field :active, Boto::Boolean
  end

  class Event < Boto::Model
    field :on, Date
    field :at, Time
    field :score, Float
    field :payload, Boto::Json, required: false
  end

  class Order < Boto::Model
    field :code, String
    compile!(ids: :uuid_v7)
  end

  class Note < Boto::Model
    timestamps false
    field :body, String
  end

  class Label < Boto::Model
    id false
    field :text, String
  end

  class ProductTag < Boto::Model
    id false
    timestamps false
    belongs_to :product
    belongs_to :tag
  end

  class ManualKey < Boto::Model
    id false
    field :id, Integer
    field :label, String
  end
end

module Boto
  class ModelTest < Minitest::Test
    def invalid_errors(model, **attrs)
      error = assert_raises(Model::Invalid) { model.new(**attrs) }
      error.errors.map { |item| [item[:field], item[:message]] }
    end

    def product(**overrides)
      ModelTestShop::Product.new(name: "Café", price: BigDecimal("12.5"), **overrides)
    end

    def test_new_builds_frozen_model_with_readers
      model = product(description: "Torrado")

      assert_predicate model, :frozen?
      assert_equal "Café", model.name
      assert_equal BigDecimal("12.5"), model.price
      assert_equal "Torrado", model.description
      assert_nil model.id
    end

    def test_optional_missing_field_is_nil
      assert_nil product.description
    end

    def test_missing_required_field_is_an_error
      assert_equal [[:name, "is required"]], invalid_errors(ModelTestShop::Product, price: BigDecimal("1"))
    end

    def test_unknown_key_is_an_error
      assert_equal [[:bogus, "is not a field"]],
                   invalid_errors(ModelTestShop::Product, name: "a", price: BigDecimal("1"), bogus: 2)
    end

    def test_every_error_is_joined_in_the_message
      error = assert_raises(Model::Invalid) { ModelTestShop::Product.new(price: BigDecimal("-1")) }

      assert_equal "name is required; price must be greater than or equal to 0", error.message
      assert_equal %i[name price], error.errors.map { |item| item[:field] }
    end

    def test_integer_rejects_string_without_conversion
      assert_equal [[:count, "must be an Integer"]], invalid_errors(ModelTestShop::Counter, count: "12")
      assert_equal 7, ModelTestShop::Counter.new(count: 7).count
    end

    def test_bigdecimal_rejects_string_and_float
      assert_equal [[:price, "must be a BigDecimal"]], invalid_errors(ModelTestShop::Product, name: "a", price: "12.5")
      assert_equal [[:price, "must be a BigDecimal"]], invalid_errors(ModelTestShop::Product, name: "a", price: 12.5)
    end

    def test_bigdecimal_rejects_more_decimal_places_than_scale
      assert_equal [[:price, "must have at most 2 decimal places"]],
                   invalid_errors(ModelTestShop::Product, name: "a", price: BigDecimal("1.234"))
    end

    def test_bigdecimal_rejects_more_integer_digits_than_precision_allows
      assert_equal [[:price, "must have at most 8 digits before the decimal point"]],
                   invalid_errors(ModelTestShop::Product, name: "a", price: BigDecimal("123456789"))
    end

    def test_bigdecimal_accepts_the_largest_value_precision_and_scale_allow
      assert_equal BigDecimal("12345678.99"), product(price: BigDecimal("12345678.99")).price
    end

    def test_float_rejects_integer
      assert_equal [[:score, "must be a Float"]],
                   invalid_errors(ModelTestShop::Event, on: Date.today, at: Time.now, score: 1)
    end

    def test_boolean_accepts_only_true_and_false
      assert_equal false, ModelTestShop::Tag.new(code: "a", rank: 1, active: false).active
      assert_equal [[:active, "must be true or false"]],
                   invalid_errors(ModelTestShop::Tag, code: "a", rank: 1, active: "true")
    end

    def test_date_and_time_reject_strings
      event = ModelTestShop::Event.new(on: Date.new(2026, 1, 2), at: Time.utc(2026, 1, 2), score: 1.0)

      assert_equal Date.new(2026, 1, 2), event.on
      assert_equal [[:on, "must be a Date"], [:at, "must be a Time"]],
                   invalid_errors(ModelTestShop::Event, on: "2026-01-02", at: "2026-01-02T00:00:00Z", score: 1.0)
    end

    def test_json_accepts_hash_and_array_only
      assert_equal({ "a" => 1 },
                   ModelTestShop::Event.new(on: Date.today, at: Time.now, score: 1.0, payload: { "a" => 1 }).payload)
      assert_equal [[:payload, "must be a Hash or an Array"]],
                   invalid_errors(ModelTestShop::Event, on: Date.today, at: Time.now, score: 1.0, payload: "{}")
    end

    def test_string_rejects_symbol
      assert_equal [[:name, "must be a String"]],
                   invalid_errors(ModelTestShop::Product, name: :cafe, price: BigDecimal("1"))
    end

    def test_number_min_and_max_are_checked
      assert_equal [[:count, "must be less than or equal to 10"]], invalid_errors(ModelTestShop::Counter, count: 11)
      assert_equal [[:count, "must be greater than or equal to 0"]], invalid_errors(ModelTestShop::Counter, count: -1)
    end

    def test_string_length_and_pattern_are_checked
      assert_equal [[:name, "must have at most 120 characters"]],
                   invalid_errors(ModelTestShop::Product, name: "a" * 121, price: BigDecimal("1"))
      assert_equal [[:code, "must match the pattern"]],
                   invalid_errors(ModelTestShop::Tag, code: "ABC", rank: 1, active: true)
    end

    def test_enum_is_checked
      assert_equal [[:rank, "must be one of: 1, 2, 3"]],
                   invalid_errors(ModelTestShop::Tag, code: "a", rank: 4, active: true)
    end

    def test_implicit_fields_with_integer_ids
      definitions = ModelTestShop::Product.compile!.field_definitions

      assert_equal %i[id name price description created_at updated_at], definitions.map(&:name)
      assert_equal Integer, definitions.first.type
      refute definitions.first.required
      assert_equal Time, definitions.last.type
    end

    def test_implicit_id_follows_uuid_v7
      model = ModelTestShop::Order.new(id: "0190f3a8-7c1d-7b2e-9f00-1a2b3c4d5e6f", code: "A1")

      assert_equal "0190f3a8-7c1d-7b2e-9f00-1a2b3c4d5e6f", model.id
      assert_equal [[:id, "must be a lowercase UUID"]],
                   invalid_errors(ModelTestShop::Order, id: "0190F3A8-7C1D-7B2E-9F00-1A2B3C4D5E6F", code: "A1")
    end

    def test_timestamps_false_removes_implicit_timestamps
      assert_equal %i[id body], ModelTestShop::Note.compile!.field_definitions.map(&:name)
      assert_equal %i[id body], ModelTestShop::Note.new(body: "x").to_h.keys
    end

    def test_compile_is_idempotent
      model = ModelTestShop::Product
      model.compile!
      count = model.field_definitions.size

      assert_same model, model.compile!
      assert_equal count, model.field_definitions.size
      assert_predicate model, :compiled?
    end

    def test_field_after_compile_is_frozen_error
      klass = Class.new(Boto::Model)
      klass.compile!

      assert_raises(FrozenError) { klass.field :late, String }
      assert_raises(FrozenError) { klass.timestamps false }
    end

    def test_to_h_lists_every_field_in_order
      model = product

      assert_equal({ id: nil, name: "Café", price: BigDecimal("12.5"), description: nil, created_at: nil, updated_at: nil },
                   model.to_h)
    end

    def test_with_returns_a_validated_copy
      original = product
      changed = original.with(price: BigDecimal("13"))

      assert_equal BigDecimal("13"), changed.price
      assert_equal BigDecimal("12.5"), original.price
      assert_predicate changed, :frozen?
    end

    def test_with_rejects_invalid_change
      error = assert_raises(Model::Invalid) { product.with(price: "13") }

      assert_equal "price must be a BigDecimal", error.message
    end

    def test_equality_is_by_value_and_class
      assert_equal product, product
      assert_eql product, product
      refute_equal product, product(name: "Chá")
      refute_equal product, product.to_h
    end

    def test_equal_models_are_one_hash_key
      counts = { product => 1 }

      assert_equal 1, counts[product]
      assert_equal product.hash, product.with.hash
    end

    def test_pattern_matching_uses_deconstruct_keys
      matched = case product
                in { price: BigDecimal => price, name: } then [name, price]
                end

      assert_equal ["Café", BigDecimal("12.5")], matched
    end

    def test_inspect_shows_fields_in_order
      model = ModelTestShop::Counter.new(count: 3)

      assert_equal "#<ModelTestShop::Counter id=nil count=3 created_at=nil updated_at=nil>", model.inspect
    end

    def test_new_compiles_a_model_that_was_not_compiled
      klass = Class.new(Boto::Model) { field :x, Integer }

      refute_predicate klass, :compiled?
      klass.new(x: 1)

      assert_predicate klass, :compiled?
    end

    def test_inheriting_from_a_model_is_an_error
      error = assert_raises(ArgumentError) do
        Class.new(ModelTestShop::Product)
      end

      assert_match(/cannot inherit/, error.message)
    end

    def test_id_false_removes_the_implicit_id
      assert_equal %i[text created_at updated_at], ModelTestShop::Label.compile!.field_definitions.map(&:name)
      refute_predicate ModelTestShop::Label, :id?
      assert_predicate ModelTestShop::Product, :id?
      refute_respond_to ModelTestShop::Label.new(text: "x"), :id
    end

    def test_id_false_model_supports_new_with_equality_and_inspect
      label = ModelTestShop::Label.new(text: "a")

      assert_equal({ text: "a", created_at: nil, updated_at: nil }, label.to_h)
      assert_equal label, label.with
      assert_equal label.hash, label.with.hash
      assert_equal "#<ModelTestShop::Label text=\"a\" created_at=nil updated_at=nil>", label.inspect
      matched = case label
                in { text: } then text
                end

      assert_equal "a", matched
    end

    def test_id_accepts_only_false
      [true, nil, 0].each do |value|
        error = assert_raises(ArgumentError) { Class.new(Boto::Model).id(value) }

        assert_equal "id must be false", error.message
      end
    end

    def test_id_after_compile_is_frozen_error
      klass = Class.new(Boto::Model)
      klass.compile!

      assert_raises(FrozenError) { klass.id false }
    end

    def test_implicit_id_still_rejects_a_declared_id_field
      error = assert_raises(ArgumentError) { Class.new(Boto::Model) { field :id, Integer }.compile! }

      assert_equal "duplicate field id", error.message
    end

    def test_id_false_allows_a_declared_id_field
      assert_equal %i[id label created_at updated_at], ModelTestShop::ManualKey.compile!.field_definitions.map(&:name)
      assert_equal 9, ModelTestShop::ManualKey.new(id: 9, label: "x").id
      assert_equal [[:id, "is required"]], invalid_errors(ModelTestShop::ManualKey, label: "x")
    end

    def test_model_without_id_takes_both_foreign_keys_from_relationships
      tag = ModelTestShop::Tag.new(id: 3, code: "a", rank: 1, active: true)
      join = ModelTestShop::ProductTag.new(product: product(id: 7), tag:)

      assert_equal %i[product_id tag_id], ModelTestShop::ProductTag.compile!.field_definitions.map(&:name)
      assert_equal({ product_id: 7, tag_id: 3 }, join.to_h)
      assert_equal [[:product_id, "is required"], [:tag_id, "is required"]], invalid_errors(ModelTestShop::ProductTag)
    end

    def test_infer_shape_fills_what_the_model_leaves_undeclared
      klass = Class.new(Boto::Model) { field :x, Integer }
      klass.infer_shape!(id: false, timestamps: false)

      refute_predicate klass, :id?
      refute_predicate klass, :timestamps?
      assert_equal %i[x], klass.compile!.field_definitions.map(&:name)
    end

    def test_infer_shape_keeps_what_the_model_declares
      klass = Class.new(Boto::Model) do
        id false
        timestamps true
        field :x, Integer
      end
      klass.infer_shape!(id: true, timestamps: false)

      refute_predicate klass, :id?
      assert_predicate klass, :timestamps?
    end

    def test_infer_shape_after_compile_is_frozen_error
      klass = Class.new(Boto::Model)
      klass.compile!

      assert_raises(FrozenError) { klass.infer_shape!(id: false, timestamps: false) }
    end

    def test_prepare_keeps_the_ids_for_compile_without_arguments
      klass = Class.new(Boto::Model) { field :x, Integer }
      klass.prepare!(ids: :uuid_v4)

      assert_equal Boto::Uuid, klass.compile!.field_definitions.find { it.name == :id }.type
      assert_equal :uuid_v4, klass.ids
    end

    def test_new_compiles_with_the_prepared_ids
      klass = Class.new(Boto::Model) { field :x, Integer }
      klass.prepare!(ids: :uuid_v7)
      klass.new(x: 1)

      assert_equal :uuid_v7, klass.ids
    end

    def test_prepare_after_compile_is_frozen_error
      klass = Class.new(Boto::Model)
      klass.compile!

      assert_raises(FrozenError) { klass.prepare!(ids: :uuid_v7) }
    end

    private

    def assert_eql(left, right)
      assert left.eql?(right), "expected #{left.inspect} to be eql? to #{right.inspect}"
    end
  end
end
