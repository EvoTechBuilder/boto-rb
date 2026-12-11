# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::DeprecatedInputTest < Minitest::Test
  include WebWarningsHelpers

  COMPONENT_TEMPLATE = File.expand_path("../../../../templates/generate/component/file.rb.erb", __dir__)

  def test_an_input_in_a_component_is_pointed_out_with_its_file_and_line
    cart = "class Cart < Boto::Component\n  input :count, Integer\nend\n"
    warnings = warnings_for("components/cart.rb" => cart)

    assert_equal 1, warnings.size
    assert_includes warnings.first,
                    "painel: components/cart.rb:2: input is deprecated, use prop :count (removed in 3.0)"
  end

  def test_an_input_in_a_view_is_pointed_out_too
    warnings = warnings_for("views/orders/index.rb" => "class Index < Boto::View\n  input :page, Integer\nend\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "views/orders/index.rb:2: input is deprecated"
  end

  def test_a_prop_is_not_pointed_out
    assert_empty warnings_for("components/cart.rb" => "class Cart < Boto::Component\n  prop :count, Integer\nend\n")
  end

  def test_an_input_read_from_a_call_with_another_receiver_is_not_pointed_out
    assert_empty warnings_for("components/cart.rb" => "class Cart\n  form.input :count\nend\n")
  end

  def test_the_component_generator_does_not_write_input
    refute_includes File.read(COMPONENT_TEMPLATE, encoding: Encoding::UTF_8), "input "
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::DeprecatedInput.new(project: PROJECT, source: source).warnings
    end
  end
end
