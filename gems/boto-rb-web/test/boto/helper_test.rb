# frozen_string_literal: true

require "test_helper"

class HelperTest < Minitest::Test
  module Money
    extend Boto::Helper

    client def money(value) = "R$ #{value}"
    def label(order) = order.to_s
  end

  def test_client_marks_the_method_and_returns_its_name
    assert_equal [:money], Money.client_helper_names
  end

  def test_a_plain_method_is_not_a_client_helper
    refute_includes Money.client_helper_names, :label
  end

  def test_the_method_still_runs_on_the_server
    assert_equal "R$ 10", Object.new.extend(Money).money(10)
  end

  def test_client_twice_keeps_one_name
    helper = Module.new do
      extend Boto::Helper

      client :stamp
      client :stamp
    end

    assert_equal [:stamp], helper.client_helper_names
  end

  def test_a_module_that_does_not_extend_it_has_no_client
    refute Module.new.respond_to?(:client)
  end
end
