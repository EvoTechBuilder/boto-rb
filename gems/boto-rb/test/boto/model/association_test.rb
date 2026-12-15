# frozen_string_literal: true

require "test_helper"

module AssociationErrorsShop
  class Store < Boto::Model
    field :name, String
    has_many :bookings
  end

  class Booking < Boto::Model
    field :day, String
    belongs_to :store
  end

  class Orphan < Boto::Model
    belongs_to :ghost
  end

  class Plain
  end

  class Pointer < Boto::Model
    belongs_to :plain, model: "AssociationErrorsShop::Plain"
  end

  class Lonely < Boto::Model
    has_many :items
  end

  class Item < Boto::Model
    field :code, String
  end

  class Glossary < Boto::Model
    id false
    field :term, String
  end

  class Definition < Boto::Model
    field :text, String
    belongs_to :glossary
  end

  class Shelf < Boto::Model
    id false
    field :label, String
    has_many :volumes
  end

  class Volume < Boto::Model
    field :title, String
    belongs_to :shelf
  end
end

module Boto
  class AssociationTest < Minitest::Test
    Association = Model::Association

    def compile_error(klass)
      error = assert_raises(ArgumentError) { klass.compile! }
      error.message
    end

    def test_belongs_to_defaults_the_key_and_leaves_the_target_to_resolution
      association = Association.build(:belongs_to, :category, model: nil, key: nil, required: true, declared: [])

      assert_equal :category_id, association.key
      assert_nil association.model_name
      assert_nil association.target
    end

    def test_has_many_key_is_set_on_resolution_from_the_owner_name
      store = AssociationErrorsShop::Store.compile!
      bookings = store.associations.find { it.name == :bookings }

      assert_equal "AssociationErrorsShop::Booking", bookings.model_name
      assert_equal AssociationErrorsShop::Booking, bookings.target
      assert_equal :store_id, bookings.key
    end

    def test_belongs_to_resolves_the_target_from_the_owner_namespace
      booking = AssociationErrorsShop::Booking.compile!
      store = booking.associations.find { it.name == :store }

      assert_equal AssociationErrorsShop::Store, store.target
      assert_equal "AssociationErrorsShop::Store", store.model_name
    end

    def test_missing_class_is_an_error
      assert_equal "AssociationErrorsShop::Orphan.ghost: model AssociationErrorsShop::Ghost not found",
                   compile_error(AssociationErrorsShop::Orphan)
    end

    def test_class_that_is_not_a_model_is_an_error
      assert_equal "AssociationErrorsShop::Pointer.plain: AssociationErrorsShop::Plain is not a Boto::Model",
                   compile_error(AssociationErrorsShop::Pointer)
    end

    def test_has_many_without_the_matching_belongs_to_is_an_error
      assert_equal "AssociationErrorsShop::Lonely.items: AssociationErrorsShop::Item has no belongs_to with key lonely_id",
                   compile_error(AssociationErrorsShop::Lonely)
    end

    def test_belongs_to_a_target_without_id_is_an_error
      assert_equal "AssociationErrorsShop::Definition.glossary: model AssociationErrorsShop::Glossary has no id",
                   compile_error(AssociationErrorsShop::Definition)
    end

    def test_has_many_from_an_owner_without_id_is_an_error
      assert_equal "AssociationErrorsShop::Shelf.volumes: model AssociationErrorsShop::Shelf has no id",
                   compile_error(AssociationErrorsShop::Shelf)
    end

    def test_options_must_have_their_types
      assert_raises(ArgumentError) do
        Association.build(:belongs_to, :x, model: :X, key: nil, required: true, declared: [])
      end
      assert_raises(ArgumentError) do
        Association.build(:belongs_to, :x, model: nil, key: "x_id", required: true, declared: [])
      end
    end

    def test_read_raises_for_an_unloaded_value
      assert_equal 1, Association.read(1, :x)
      assert_raises(Model::NotLoadedError) { Association.read(Association::UNLOADED, :x) }
    end
  end
end
