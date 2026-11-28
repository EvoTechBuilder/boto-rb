# frozen_string_literal: true

require "test_helper"

module Boto
  class NamingTest < Minitest::Test
    def test_camelize_joins_words_into_a_class_name
      assert_equal "Category", Model::Naming.camelize(:category)
      assert_equal "OrderItem", Model::Naming.camelize("order_item")
    end

    def test_underscore_splits_a_class_name_into_words
      assert_equal "category", Model::Naming.underscore("Category")
      assert_equal "order_item", Model::Naming.underscore("OrderItem")
    end

    def test_singular_follows_the_plural_rules_of_has_many
      assert_equal "product", Model::Naming.singular(:products)
      assert_equal "category", Model::Naming.singular(:categories)
      assert_equal "address", Model::Naming.singular(:address)
    end
  end
end
