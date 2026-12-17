# frozen_string_literal: true

require "test_helper"

module RestoreShop
  class Ticket < Boto::Model
    field :code, String
    field :title, String
    field :seats, Integer
    field :notes, String, required: false
    field :priority, Integer, required: false
    field :status, String
  end

  class Store < Boto::Model
    field :name, String
    has_many :orders
  end

  class Order < Boto::Model
    field :code, String
    belongs_to :store
  end

  class Custom < Boto::Model
    field :code, String

    def initialize(**attrs)
      super
    end
  end
end

module Boto
  class Model
    class RestoreTest < Minitest::Test
      TICKET_FIELDS = %i[id code title seats notes priority status created_at updated_at].freeze

      def ticket_values
        [1, "T1", "Show", 40, nil, nil, "open", nil, nil]
      end

      def test_field_order_is_the_order_restore_reads_by_position
        assert_equal TICKET_FIELDS, RestoreShop::Ticket.compile!.field_names
      end

      def test_restore_stores_values_by_position_and_freezes
        ticket = RestoreShop::Ticket.restore(ticket_values)

        assert_equal 1, ticket.id
        assert_equal "T1", ticket.code
        assert_equal "Show", ticket.title
        assert_equal 40, ticket.seats
        assert_equal "open", ticket.status
        assert_predicate ticket, :frozen?
      end

      def test_restore_equals_new_with_the_same_data
        built = RestoreShop::Ticket.new(id: 1, code: "T1", title: "Show", seats: 40, status: "open")
        restored = RestoreShop::Ticket.restore(built.to_h.values)

        assert_equal built, restored
        assert_equal built.to_h, restored.to_h
      end

      def test_restore_does_not_validate
        ticket = RestoreShop::Ticket.restore([nil, nil, 123, "x", nil, nil, nil, nil, nil])

        assert_equal 123, ticket.title
      end

      def test_new_still_validates_everything
        error = assert_raises(Model::Invalid) do
          RestoreShop::Ticket.new(code: 1, title: "Show", seats: 40, status: "open")
        end

        assert_equal %i[code], error.errors.map { it[:field] }
      end

      def test_restore_links_loaded_relationships_as_new_does
        store = RestoreShop::Store.new(id: 1, name: "Loja")
        order = RestoreShop::Order.new(code: "A", store:)
        restored = RestoreShop::Order.restore(order.to_h.values, store:)

        assert_same store, restored.store
        assert_equal order, restored
      end

      def test_restore_of_has_many_links_the_collection
        store = RestoreShop::Store.new(id: 1, name: "Loja")
        order = RestoreShop::Order.new(code: "A", store:)
        restored_store = RestoreShop::Store.restore(store.to_h.values, orders: [order])

        assert_equal [order], restored_store.orders
      end

      def test_restore_without_relations_leaves_them_unloaded
        store = RestoreShop::Store.new(id: 1, name: "Loja")
        order = RestoreShop::Order.restore(RestoreShop::Order.new(code: "A", store:).to_h.values)

        error = assert_raises(Model::NotLoadedError) { order.store }
        assert_match(/store is not loaded/, error.message)
      end

      def test_redefined_initialize_is_a_declaration_error
        error = assert_raises(Model::Invalid) { RestoreShop::Custom.compile! }

        assert_equal "initialize", error.errors.first[:field].to_s
        assert_match(/restore skips its code/, error.message)
      end

      def test_input_names_is_a_frozen_set
        names = RestoreShop::Order.compile!.input_names

        assert_kind_of Set, names
        assert_predicate names, :frozen?
        assert_includes names, :store
        assert_includes names, :store_id
      end

      def test_restore_allocates_only_the_instance
        values = ticket_values
        RestoreShop::Ticket.restore(values)

        assert_equal 1, allocations { RestoreShop::Ticket.restore(values) }
      end

      # The first run of a measured line allocates a harness object, so the window is repeated and the last is kept.
      def allocations(&)
        Array.new(2) { window(&) }.last
      end

      def window
        before = GC.stat(:total_allocated_objects)
        yield
        GC.stat(:total_allocated_objects) - before
      end
    end
  end
end
