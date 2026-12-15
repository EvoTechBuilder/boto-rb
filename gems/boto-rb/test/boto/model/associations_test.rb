# frozen_string_literal: true

require "test_helper"

module AssociationsTestShop
  class Category < Boto::Model
    field :name, String
    has_many :products
  end

  class Product < Boto::Model
    field :name, String
    belongs_to :category
  end

  class Review < Boto::Model
    field :body, String
    belongs_to :product, required: false
  end
end

module AssociationsUuidShop
  class Brand < Boto::Model
    field :name, String
    has_many :items
  end

  class Item < Boto::Model
    field :sku, String
    belongs_to :brand
  end
end

module Boto
  class ModelAssociationsTest < Minitest::Test
    UUID = "0190f3a8-7c1d-7b2e-9f00-1a2b3c4d5e6f"

    def setup
      AssociationsUuidShop::Brand.compile!(ids: :uuid_v7)
      AssociationsUuidShop::Item.compile!(ids: :uuid_v7)
    end

    def invalid_errors(model, **attrs)
      error = assert_raises(Model::Invalid) { model.new(**attrs) }
      error.errors.map { |item| [item[:field], item[:message]] }
    end

    def category(id: 7)
      AssociationsTestShop::Category.new(id:, name: "Café")
    end

    def product(**overrides)
      AssociationsTestShop::Product.new(name: "Café", category_id: 7, **overrides)
    end

    def test_belongs_to_declares_a_required_integer_foreign_key
      definition = AssociationsTestShop::Product.compile!.field_definitions.find { it.name == :category_id }

      assert_equal Integer, definition.type
      assert_predicate definition, :required
    end

    def test_optional_belongs_to_declares_an_optional_foreign_key
      definition = AssociationsTestShop::Review.compile!.field_definitions.find { it.name == :product_id }

      refute_predicate definition, :required
      assert_nil AssociationsTestShop::Review.new(body: "x").product_id
    end

    def test_foreign_key_follows_the_uuid_ids_of_the_project
      definition = AssociationsUuidShop::Item.field_definitions.find { it.name == :brand_id }

      assert_equal Boto::Uuid, definition.type
      assert_equal UUID, AssociationsUuidShop::Item.new(sku: "A", brand_id: UUID).brand_id
    end

    def test_passing_the_loaded_instance_fills_the_foreign_key
      loaded = AssociationsTestShop::Product.new(name: "Café", category: category(id: 7))

      assert_equal 7, loaded.category_id
      assert_equal 7, loaded.category.id
    end

    def test_passing_the_loaded_uuid_instance_fills_the_uuid_foreign_key
      brand = AssociationsUuidShop::Brand.new(id: UUID, name: "Acme")

      assert_equal UUID, AssociationsUuidShop::Item.new(sku: "A", brand:).brand_id
    end

    def test_foreign_key_that_differs_from_the_loaded_relationship_is_an_error
      assert_equal [[:category_id, "does not match category"]],
                   invalid_errors(AssociationsTestShop::Product, name: "Café", category: category(id: 7),
                                                                 category_id: 8)
    end

    def test_matching_foreign_key_is_accepted
      assert_equal 7, product(category: category(id: 7), category_id: 7).category_id
    end

    def test_relationship_must_be_an_instance_of_the_target
      assert_equal [[:category, "must be a AssociationsTestShop::Category"]],
                   invalid_errors(AssociationsTestShop::Product, name: "Café", category: "7", category_id: 7)
    end

    def test_required_relationship_rejects_nil
      assert_equal [[:category, "is required"]],
                   invalid_errors(AssociationsTestShop::Product, name: "Café", category: nil, category_id: 7)
    end

    def test_required_foreign_key_is_an_error
      assert_equal [[:category_id, "is required"]], invalid_errors(AssociationsTestShop::Product, name: "Café")
    end

    def test_reading_a_relationship_that_is_not_loaded_raises
      error = assert_raises(Model::NotLoadedError) { product.category }

      assert_equal "category is not loaded; pass includes: :category", error.message
    end

    def test_optional_relationship_can_be_loaded_as_nil
      assert_nil AssociationsTestShop::Review.new(body: "x", product: nil).product
    end

    def test_has_many_loads_an_array_of_targets
      listed = product
      loaded = AssociationsTestShop::Category.new(name: "Bebidas", products: [listed])

      assert_equal [listed], loaded.products
    end

    def test_has_many_loaded_empty_list_is_a_value
      assert_empty AssociationsTestShop::Category.new(name: "Vazia", products: []).products
    end

    def test_has_many_rejects_other_types
      assert_equal [[:products, "must be an Array of AssociationsTestShop::Product"]],
                   invalid_errors(AssociationsTestShop::Category, name: "x", products: [category])
      assert_equal [[:products, "must be an Array of AssociationsTestShop::Product"]],
                   invalid_errors(AssociationsTestShop::Category, name: "x", products: "x")
    end

    def test_reading_a_has_many_that_is_not_loaded_raises
      error = assert_raises(Model::NotLoadedError) { AssociationsTestShop::Category.new(name: "x").products }

      assert_equal "products is not loaded; pass includes: :products", error.message
    end

    def test_to_h_equality_and_hash_ignore_relationships
      loaded = product(category: category(id: 7))
      plain = product

      assert_equal plain.to_h, loaded.to_h
      refute_includes loaded.to_h.keys, :category
      assert_equal plain, loaded
      assert_equal plain.hash, loaded.hash
    end

    def test_with_keeps_the_loaded_relationship
      original = product(category: category(id: 7))
      changed = original.with(name: "Chá")

      assert_equal "Chá", changed.name
      assert_same original.category, changed.category
    end

    def test_with_changed_foreign_key_drops_the_stale_relationship
      changed = product(category: category(id: 7)).with(category_id: 9)

      assert_equal 9, changed.category_id
      assert_raises(Model::NotLoadedError) { changed.category }
    end

    def test_with_accepts_a_new_relationship
      changed = product(category: category(id: 7)).with(category: category(id: 9))

      assert_equal 9, changed.category_id
      assert_equal 9, changed.category.id
    end

    def test_relationship_name_cannot_repeat_a_field
      error = assert_raises(ArgumentError) do
        Class.new(Boto::Model) do
          field :category, String
          belongs_to :category, model: "AssociationsTestShop::Category"
        end
      end

      assert_equal "duplicate field category", error.message
    end

    def test_foreign_key_cannot_repeat_a_field
      klass = Class.new(Boto::Model) do
        field :category_id, Integer
        belongs_to :category, model: "AssociationsTestShop::Category"
      end

      error = assert_raises(ArgumentError) { klass.compile! }
      assert_equal "duplicate field category_id", error.message
    end

    def test_field_cannot_share_a_name_with_a_relationship
      klass = Class.new(Boto::Model) do
        belongs_to :owner, model: "AssociationsTestShop::Category"
        field :owner, String
      end

      error = assert_raises(ArgumentError) { klass.compile! }
      assert_equal "owner is both a field and an association", error.message
    end

    def test_relationships_cannot_be_declared_after_compile
      klass = Class.new(Boto::Model)
      klass.compile!

      assert_raises(FrozenError) { klass.belongs_to :owner, model: "AssociationsTestShop::Category" }
    end

    def test_models_that_reference_each_other_resolve
      categories = AssociationsTestShop::Category.compile!.associations
      products = AssociationsTestShop::Product.compile!.associations

      assert_equal AssociationsTestShop::Product, categories.find { it.name == :products }.target
      assert_equal AssociationsTestShop::Category, products.find { it.name == :category }.target
    end
  end
end
