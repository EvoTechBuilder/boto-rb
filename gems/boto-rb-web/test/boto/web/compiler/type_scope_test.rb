# frozen_string_literal: true

require "test_helper"
require "support/expression_cart"

class TypeScopeTest < Minitest::Test
  def scope = Boto::Web::Compiler::TypeScope.new(ExpressionTestCart)

  def test_lookup_of_state_input_and_computed
    assert_equal({ kind: :state, type: :boolean }, scope.lookup(:open))
    assert_equal({ kind: :input, type: :integer }, scope.lookup(:customer_id))
    assert_equal({ kind: :computed, type: :decimal }, scope.lookup(:total))
  end

  def test_lookup_of_a_view_param_is_an_input_with_its_declared_type
    assert_equal({ kind: :input, type: :integer }, Boto::Web::Compiler::TypeScope.new(WriterParamPage).lookup(:id))
  end

  def test_lookup_of_a_list_of_schemas
    assert_equal({ kind: :state, type: [:list, [:schema, ExpressionTestItem]] }, scope.lookup(:items))
  end

  def test_lookup_of_an_unknown_name_is_nil
    assert_nil scope.lookup(:nope)
  end

  def test_computed_with_a_constant_is_server
    assert_equal({ kind: :computed, type: :server }, scope.lookup(:server_total))
  end

  def test_computed_with_more_than_one_statement_is_server
    assert_equal({ kind: :computed, type: :server }, scope.lookup(:two_steps))
  end

  def test_computed_that_reads_itself_is_server
    assert_equal({ kind: :computed, type: :server }, scope.lookup(:self_reading))
  end

  def test_computed_string_type_comes_from_its_body
    assert_equal({ kind: :computed, type: :string }, scope.lookup(:label))
  end

  def test_local_wins_over_a_component_name
    local = scope.with_local(:open, :string)

    assert_equal({ kind: :local, type: :string }, local.lookup(:open))
    assert_equal({ kind: :state, type: :boolean }, scope.lookup(:open))
  end

  def test_a_client_helper_is_known_by_its_name
    helpers = Boto::Web::Compiler::TypeScope.new(ExpressionTestCart, helpers: %i[money])

    assert helpers.client_helper?(:money)
    refute helpers.client_helper?(:open)
    assert helpers.with_local(:x, :string).client_helper?(:money)
  end

  def test_without_a_component_only_the_locals_are_known
    params = Boto::Web::Compiler::TypeScope.new(nil, locals: { value: :any })

    assert_equal({ kind: :local, type: :any }, params.lookup(:value))
    assert_nil params.lookup(:open)
  end

  def test_with_local_keeps_the_other_names
    item = scope.with_local(:item, [:schema, ExpressionTestItem])

    assert_equal({ kind: :local, type: [:schema, ExpressionTestItem] }, item.lookup(:item))
    assert_equal({ kind: :state, type: :boolean }, item.lookup(:open))
  end
end
