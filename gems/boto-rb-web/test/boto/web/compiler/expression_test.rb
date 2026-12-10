# frozen_string_literal: true

require "test_helper"
require "support/expression_cart"

class ExpressionTest < Minitest::Test
  Expression = Boto::Web::Compiler::Expression
  SERVER = Expression::SERVER
  ITEM = [:schema, ExpressionTestItem]

  def scope(**locals)
    locals.inject(Boto::Web::Compiler::TypeScope.new(ExpressionTestCart)) do |current, (name, type)|
      current.with_local(name, type)
    end
  end

  def compile(source, assignment: false, scope: self.scope) = Expression.compile(source, scope, assignment:)

  def assert_js(source, js:, type:, deps: [], assignment: false, scope: self.scope)
    result = compile(source, assignment:, scope:)

    refute_same SERVER, result, "#{source} should compile to JavaScript"
    assert_equal js, result.js
    assert_equal type, result.type
    assert_equal deps, result.deps
  end

  def assert_server(source, assignment: false, scope: self.scope)
    assert_same SERVER, compile(source, assignment:, scope:), "#{source} should stay on the server"
  end

  # Literals

  def test_integer_float_and_booleans
    assert_js "42", js: "42", type: :integer
    assert_js "1.5", js: "1.5", type: :float
    assert_js "nil", js: "null", type: :nil
    assert_js "true", js: "true", type: :boolean
    assert_js "false", js: "false", type: :boolean
  end

  def test_string_and_symbol_are_strings
    assert_js "'oi'", js: '"oi"', type: :string
    assert_js ":acao", js: '"acao"', type: :string
  end

  def test_interpolation_becomes_a_template_literal
    assert_js '"Total: #{items.size}"', js: "`Total: ${R.str($.items.length)}`", type: :string, deps: [:items]
  end

  def test_array_literal_takes_the_common_item_type
    assert_js "[1, 2]", js: "[1, 2]", type: [:list, :integer]
    assert_js "[1, 'a']", js: '[1, "a"]', type: [:list, :any]
  end

  def test_hash_literal_quotes_its_keys
    assert_js "{ 'w-1/2' => open, k: 1 }", js: '{"w-1/2": $.open, "k": 1}', type: :hash, deps: [:open]
  end

  # Names and fields

  def test_state_input_and_computed_reads
    assert_js "open", js: "$.open", type: :boolean, deps: [:open]
    assert_js "customer_id", js: "$.customer_id", type: :integer, deps: [:customer_id]
    assert_js "total", js: "$.total", type: :decimal, deps: [:total]
    assert_js "label", js: "$.label", type: :string, deps: [:label]
  end

  def test_names_that_stay_on_the_server
    assert_server "unknown_name"
    assert_server "server_total"
    assert_server "self_reading"
    assert_server "ratio"
  end

  def test_csrf_token_reads_the_meta_in_the_browser
    assert_js "csrf_token", js: "R.csrf()", type: :string, deps: []
    assert_js "csrf_token", js: "csrf_token", type: :string, scope: scope(csrf_token: :string)
  end

  def test_schema_field_and_element_field
    assert_js "items.first.name", js: "R.first($.items).name", type: :string, deps: [:items]
  end

  def test_unknown_field_raises_with_field_and_schema_names
    error = assert_raises(Boto::Web::Compiler::Error) do
      compile("item.nome_que_nao_existe", scope: scope(item: ITEM))
    end

    assert_includes error.message, "nome_que_nao_existe"
    assert_includes error.message, "ExpressionTestItem"
  end

  def test_event_field_is_any
    event_scope = scope(event: :any)

    assert_js "event.value", js: "event.value", type: :any, scope: event_scope
    assert_server "event.value.strip", scope: event_scope
  end

  # Logic

  def test_negation_uses_ruby_truthiness
    assert_js "!open", js: "!R.t($.open)", type: :boolean, deps: [:open]
  end

  def test_and_or_keep_the_right_side_lazy
    assert_js "open && coupon", js: "R.and($.open, () => $.coupon)", type: :any, deps: %i[open coupon]
    assert_js "open || items.empty?", js: "R.or($.open, () => ($.items.length === 0))", type: :boolean,
                                     deps: %i[open items]
  end

  def test_ternary
    assert_js "open ? 1 : 2", js: "(R.t($.open) ? 1 : 2)", type: :integer, deps: [:open]
  end

  def test_assignment_to_a_state_only_when_allowed
    assert_js "open = !open", js: "$.open = !R.t($.open)", type: :boolean, deps: [:open], assignment: true
    assert_server "open = !open"
    assert_server "unknown = 1", assignment: true
  end

  def test_assignment_takes_the_event_value
    event_scope = scope(event: :any)

    assert_js "coupon = event.value", js: "$.coupon = event.value", type: :any, assignment: true, scope: event_scope
  end

  # Comparison and arithmetic

  def test_equality_uses_structural_equal_or_decimal_equal
    assert_js "quantity == 3", js: "R.eq($.quantity, 3)", type: :boolean, deps: [:quantity]
    assert_js "quantity != 3", js: "!R.eq($.quantity, 3)", type: :boolean, deps: [:quantity]
    assert_js "discount == 0", js: "D.eq($.discount, D.from(0))", type: :boolean, deps: [:discount]
    assert_js "discount == quantity", js: "D.eq($.discount, D.from($.quantity))", type: :boolean,
                                     deps: %i[discount quantity]
  end

  def test_ordering_on_numbers_and_decimals
    assert_js "quantity <= 3", js: "($.quantity <= 3)", type: :boolean, deps: [:quantity]
    assert_js "discount > 10", js: "D.gt($.discount, D.from(10))", type: :boolean, deps: [:discount]
    assert_server "discount < 1.5"
    assert_server "coupon > 'a'"
  end

  def test_integer_float_and_string_arithmetic
    assert_js "quantity + 1", js: "($.quantity + 1)", type: :integer, deps: [:quantity]
    assert_js "quantity * 2.0", js: "($.quantity * 2.0)", type: :float, deps: [:quantity]
    assert_js "coupon + 'x'", js: '($.coupon + "x")', type: :string, deps: [:coupon]
  end

  def test_decimal_arithmetic_goes_through_the_runtime
    assert_js "discount + 1", js: "D.add($.discount, D.from(1))", type: :decimal, deps: [:discount]
    assert_js "discount - discount", js: "D.sub($.discount, $.discount)", type: :decimal, deps: [:discount]
    assert_js "discount * quantity", js: "D.mul($.discount, D.from($.quantity))", type: :decimal,
                                    deps: %i[discount quantity]
  end

  def test_integer_division_and_modulo_go_through_the_runtime
    assert_js "quantity / 60", js: "R.div($.quantity, 60)", type: :integer, deps: [:quantity]
    assert_js "quantity % 60", js: "R.mod($.quantity, 60)", type: :integer, deps: [:quantity]
  end

  def test_float_and_decimal_division_stay_on_the_server
    assert_server "quantity / 2.0"
    assert_server "quantity % 2.0"
    assert_server "items.sum(&:price) / 2"
    assert_server "coupon * 2"
  end

  # Lists

  def test_size_empty_any_and_none_without_block
    assert_js "items.size", js: "$.items.length", type: :integer, deps: [:items]
    assert_js "items.length", js: "$.items.length", type: :integer, deps: [:items]
    assert_js "items.count", js: "$.items.length", type: :integer, deps: [:items]
    assert_js "items.empty?", js: "($.items.length === 0)", type: :boolean, deps: [:items]
    assert_js "items.any?", js: "($.items.length > 0)", type: :boolean, deps: [:items]
    assert_js "items.none?", js: "($.items.length === 0)", type: :boolean, deps: [:items]
  end

  def test_first_last_and_include
    assert_js "items.first", js: "R.first($.items)", type: ITEM, deps: [:items]
    assert_js "items.last", js: "R.last($.items)", type: ITEM, deps: [:items]
    assert_js "tags.include?('a')", js: 'R.include($.tags, "a")', type: :boolean, deps: [:tags]
  end

  def test_sum_without_block_on_decimals
    assert_js "items.map(&:price).sum", js: "D.sum(R.map($.items, (x) => x.price))", type: :decimal,
                                        deps: [:items]
  end

  def test_block_methods_with_a_named_param
    assert_js "items.map { |item| item.name }", js: "R.map($.items, (item) => item.name)",
                                                type: [:list, :string], deps: [:items]
    assert_js "items.select { |i| i.active }", js: "R.select($.items, (i) => i.active)", type: [:list, ITEM],
                                               deps: [:items]
    assert_js "items.filter { |i| i.active }", js: "R.select($.items, (i) => i.active)", type: [:list, ITEM],
                                               deps: [:items]
    assert_js "items.reject { |i| i.active }", js: "R.reject($.items, (i) => i.active)", type: [:list, ITEM],
                                               deps: [:items]
    assert_js "items.find { |i| i.active }", js: "R.find($.items, (i) => i.active)", type: ITEM, deps: [:items]
  end

  def test_block_predicates_and_counts
    assert_js "items.count { |i| i.active }", js: "R.count($.items, (i) => i.active)", type: :integer,
                                             deps: [:items]
    assert_js "items.any? { |i| i.active }", js: "R.any($.items, (i) => i.active)", type: :boolean, deps: [:items]
    assert_js "items.all? { |i| i.active }", js: "R.all($.items, (i) => i.active)", type: :boolean, deps: [:items]
    assert_js "items.none? { |i| i.active }", js: "R.none($.items, (i) => i.active)", type: :boolean,
                                             deps: [:items]
  end

  def test_sum_with_block_on_decimals_and_integers
    assert_js "items.sum(&:price) - discount",
              js: "D.sub(D.sum(R.map($.items, (x) => x.price)), $.discount)", type: :decimal,
              deps: %i[items discount]
    assert_js "items.sum { |i| i.qty }", js: "R.sum(R.map($.items, (i) => i.qty))", type: :integer,
                                         deps: [:items]
  end

  def test_map_with_numbered_and_it_params
    assert_js "items.map { _1.price * _1.qty }", js: "R.map($.items, (_1) => D.mul(_1.price, D.from(_1.qty)))",
                                                 type: [:list, :decimal], deps: [:items]
    assert_js "items.map { it.active }", js: "R.map($.items, (it) => it.active)", type: [:list, :boolean],
                                         deps: [:items]
  end

  def test_sort_by_with_symbol_and_block
    assert_js "items.sort_by(&:qty)", js: "R.sortBy($.items, (x) => x.qty)", type: [:list, ITEM], deps: [:items]
    assert_js "items.sort_by { |i| i.name }", js: "R.sortBy($.items, (i) => i.name)", type: [:list, ITEM],
                                              deps: [:items]
    assert_server "items.sort_by { |i| i.price }"
  end

  def test_block_bodies_outside_the_subset_stay_on_the_server
    assert_server "items.map { |i| ApplyCoupon.call }"
    assert_server "items.each { |i| i }"
    assert_server "items.map { |new| new.name }"
    assert_server "items.map(&:nope.to_s)"
  end

  def test_field_missing_inside_a_symbol_block_raises
    assert_raises(Boto::Web::Compiler::Error) { compile("items.map(&:nope)") }
  end

  # Strings

  def test_string_methods_with_runtime_helpers
    assert_js "coupon.strip", js: "R.strip($.coupon)", type: :string, deps: [:coupon]
    assert_js "coupon.upcase", js: "R.upcase($.coupon)", type: :string, deps: [:coupon]
    assert_js "coupon.downcase", js: "R.downcase($.coupon)", type: :string, deps: [:coupon]
    assert_js "coupon.start_with?('A')", js: 'R.startWith($.coupon, "A")', type: :boolean, deps: [:coupon]
    assert_js "coupon.end_with?('Z')", js: 'R.endWith($.coupon, "Z")', type: :boolean, deps: [:coupon]
    assert_js "coupon.to_s", js: "R.str($.coupon)", type: :string, deps: [:coupon]
    assert_js "quantity.to_s", js: "R.str($.quantity)", type: :string, deps: [:quantity]
  end

  def test_nil_check
    assert_js "coupon.nil?", js: "($.coupon == null)", type: :boolean, deps: [:coupon]
  end

  def test_string_size_is_not_in_the_subset
    assert_server "coupon.size"
  end

  # Helpers and pending

  def test_client_helpers
    assert_js "currency(discount)", js: "H.currency($.discount)", type: :string, deps: [:discount]
    assert_js "number(discount, precision: 2)", js: 'H.number($.discount, {"precision": 2})', type: :string,
                                                deps: [:discount]
    assert_js "pluralize(items.size, 'item')", js: 'H.pluralize($.items.length, "item")', type: :string,
                                               deps: [:items]
    assert_js "truncate(coupon, length: 10)", js: 'H.truncate($.coupon, {"length": 10})', type: :string,
                                              deps: [:coupon]
  end

  def test_series_helpers_for_dates_and_times
    assert_js "time(coupon)", js: "H.time($.coupon)", type: :string, deps: [:coupon]
    assert_js "date(coupon)", js: "H.date($.coupon)", type: :string, deps: [:coupon]
  end

  def test_client_helper_calls_go_to_the_project_const
    helper_scope = Boto::Web::Compiler::TypeScope.new(ExpressionTestCart, helpers: %i[money])

    assert_js "money(discount)", js: "P.money($.discount)", type: :any, deps: [:discount], scope: helper_scope
    assert_js "money", js: "P.money()", type: :any, scope: helper_scope
    assert_server "money(discount, precision: 2)", scope: helper_scope
  end

  def test_a_name_that_is_not_a_client_helper_stays_on_the_server
    assert_server "money(discount)"
  end

  def test_pending_takes_a_literal_name
    assert_js "pending?(:checkout)", js: '$.$pending("checkout")', type: :boolean
    assert_server "pending?(name)"
  end

  # Server only

  def test_constants_and_unknown_methods_stay_on_the_server
    assert_server "ApplyCoupon.call"
    assert_server "OrderRepository.find(1)"
    assert_server "open.foo"
    assert_server "quantity.abs"
  end

  def test_syntax_error_and_several_statements_stay_on_the_server
    assert_server "items.map {"
    assert_server "1; 2"
  end
end
