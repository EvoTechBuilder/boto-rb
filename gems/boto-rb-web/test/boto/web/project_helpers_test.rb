# frozen_string_literal: true

require "test_helper"

class ProjectHelpersTest < Minitest::Test
  ProjectHelpers = Boto::Web::ProjectHelpers
  Error = Boto::Web::Compiler::Error

  module Money
    extend Boto::Helper

    client def money(value) = "R$ #{value}"
  end

  module Price
    extend Boto::Helper

    client def price(value) = currency(value)
    client def sum_label(value) = money(value)
  end

  module Left
    extend Boto::Helper

    def shout(text) = text
  end

  module Right
    extend Boto::Helper

    def shout(text) = text.upcase
  end

  module Clashing
    extend Boto::Helper

    def number(value) = value.to_s
  end

  module Stamp
    extend Boto::Helper

    client def stamp(order) = order.created_at
  end

  module Ordered
    extend Boto::Helper

    client def two(value)
      doubled = value
      doubled
    end
  end

  module Scaled
    extend Boto::Helper

    client def scaled(value, factor: 2) = value
  end

  module Plain
    def shout(text) = text
  end

  def test_client_helpers_compile_to_arrows_keyed_by_name
    helpers = ProjectHelpers.new([Money])

    assert_equal [:money], helpers.client_helper_names
    assert_equal({ money: "(value) => `R$ ${R.str(value)}`" }, helpers.client_helpers)
    assert_equal [Money], helpers.modules
  end

  def test_a_client_helper_can_call_a_series_helper_or_another_client_helper
    helpers = ProjectHelpers.new([Money, Price])

    assert_equal "(value) => H.currency(value)", helpers.client_helpers[:price]
    assert_equal "(value) => P.money(value)", helpers.client_helpers[:sum_label]
  end

  def test_a_module_without_extend_is_refused_with_its_name
    error = assert_raises(ProjectHelpers::Error) { ProjectHelpers.new([Plain]) }

    assert_includes error.message, "ProjectHelpersTest::Plain"
  end

  def test_a_name_in_two_modules_names_both
    error = assert_raises(ProjectHelpers::Error) { ProjectHelpers.new([Left, Right]) }

    assert_includes error.message, "shout"
    assert_includes error.message, "ProjectHelpersTest::Left"
    assert_includes error.message, "ProjectHelpersTest::Right"
  end

  def test_a_name_of_a_series_helper_is_refused
    error = assert_raises(ProjectHelpers::Error) { ProjectHelpers.new([Clashing]) }

    assert_includes error.message, "number"
    assert_includes error.message, "Boto::Web::Helpers"
  end

  def test_a_client_def_outside_the_subset_is_refused_with_module_and_method
    error = assert_raises(Error) { ProjectHelpers.new([Stamp]) }

    assert_includes error.message, "ProjectHelpersTest::Stamp#stamp"
    assert_includes error.message, "runs on the server"
  end

  def test_a_client_def_with_several_statements_is_refused
    error = assert_raises(Error) { ProjectHelpers.new([Ordered]) }

    assert_includes error.message, "ProjectHelpersTest::Ordered#two"
  end

  def test_a_client_def_with_keyword_params_is_refused
    error = assert_raises(Error) { ProjectHelpers.new([Scaled]) }

    assert_includes error.message, "positional"
  end

  def test_from_collects_the_modules_of_a_namespace
    namespace = Module.new
    namespace.const_set(:Money, Money)

    assert_equal [Money], ProjectHelpers.from(namespace).modules
  end
end
