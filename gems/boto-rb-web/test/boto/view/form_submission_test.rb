# frozen_string_literal: true

require "test_helper"

class ViewFormSubmissionTest < Minitest::Test
  class ItemSchema < Boto::Schema
    field :quantity, Integer, min: 1
  end

  class DishSchema < Boto::Schema
    field :name, String
    field :quantity, Integer, min: 1, max: 120
    field :items, [ItemSchema], required: false
  end

  class CreateDish < Boto::Endpoint
    post "/dishes"
    body DishSchema
  end

  class DishView < Boto::View
    form :dish, CreateDish
  end

  # Answers a fixed return or raises a fixed error, keeps the calls, and has a real browser that allows commands.
  class Invoker
    attr_accessor :answer, :error
    attr_reader :calls, :browser

    def initialize(answer: nil, error: nil)
      @answer = answer
      @error = error
      @calls = []
      @browser = Boto::Web::Browser.new(location: nil, language: nil, time_zone: nil, commands: true)
    end

    def call(klass, **params)
      @calls << [klass, params]
      raise @error if @error

      @answer
    end
  end

  def unprocessable(*errors) = Boto::Error::Unprocessable.new(errors)

  def filled_view(invoker)
    view = DishView.build(nil, invoker:)
    view.name = "Pastel"
    view.quantity = 3
    view
  end

  def test_submit_sends_the_fields_as_the_body_and_answers_the_return
    invoker = Invoker.new(answer: { id: 9 })

    assert_equal({ id: 9 }, filled_view(invoker).submit(:dish))
    assert_equal [[CreateDish, { body: { "name" => "Pastel", "quantity" => 3 } }]], invoker.calls
  end

  def test_extra_params_join_the_body_with_string_keys
    invoker = Invoker.new(answer: {})

    filled_view(invoker).submit(:dish, items: [{ quantity: 2 }])

    assert_equal({ "name" => "Pastel", "quantity" => 3, "items" => [{ quantity: 2 }] }, invoker.calls.first.last[:body])
  end

  def test_a_422_gives_the_field_its_message_and_focuses_it
    invoker = Invoker.new(error: unprocessable({ param: "name", message: "is required" }))
    view = filled_view(invoker)

    assert_nil view.submit(:dish)
    assert_equal "is required", view.name_error
    assert_equal [["focus", "#dish_name"]], invoker.browser.commands
  end

  def test_a_nested_error_goes_to_the_form_errors
    invoker = Invoker.new(error: unprocessable({ param: "items[0].quantity", message: "must be >= 1" }))
    view = filled_view(invoker)

    assert_nil view.submit(:dish)
    assert_equal ["items[0].quantity must be >= 1"], view.dish_errors
    assert_empty invoker.browser.commands
  end

  def test_the_focus_goes_to_the_first_invalid_field_of_the_schema
    invoker = Invoker.new(error: unprocessable({ param: "quantity", message: "must be >= 1" },
                                               { param: "name", message: "is required" }))

    filled_view(invoker).submit(:dish)

    assert_equal [["focus", "#dish_name"]], invoker.browser.commands
  end

  def test_a_message_with_no_param_beside_a_field_error_goes_to_the_form_errors
    invoker = Invoker.new(error: unprocessable({ param: "name", message: "is required" },
                                               { message: "dish is closed" }))
    view = filled_view(invoker)

    view.submit(:dish)

    assert_equal "is required", view.name_error
    assert_equal ["dish is closed"], view.dish_errors
  end

  def test_a_422_without_params_goes_whole_to_the_form_errors
    invoker = Invoker.new(error: Boto::Error::Unprocessable.new([], "bad dish"))
    view = filled_view(invoker)

    view.submit(:dish)

    assert_equal ["bad dish"], view.dish_errors
  end

  def test_other_errors_go_up_as_an_endpoint_error
    invoker = Invoker.new(error: Boto::Error::NotFound.new("no such dish"))

    error = assert_raises(Boto::View::EndpointError) { filled_view(invoker).submit(:dish) }

    assert_equal 404, error.status
  end

  def test_a_new_submit_clears_the_errors_of_the_last_one
    invoker = Invoker.new(error: unprocessable({ param: "name", message: "is required" }))
    view = filled_view(invoker)
    view.submit(:dish)
    invoker.error = nil
    invoker.answer = { id: 1 }

    assert_equal({ id: 1 }, view.submit(:dish))
    assert_nil view.name_error
    assert_equal [], view.dish_errors
  end

  def test_reset_empties_the_fields_and_clears_the_errors
    invoker = Invoker.new(error: unprocessable({ param: "name", message: "is required" }))
    view = filled_view(invoker)
    view.submit(:dish)

    view.reset(:dish)

    assert_nil view.name
    assert_nil view.quantity
    assert_nil view.name_error
    assert_equal [], view.dish_errors
  end

  def test_an_unknown_form_is_refused
    error = assert_raises(ArgumentError) { filled_view(Invoker.new).submit(:nope) }

    assert_includes error.message, "no form named :nope"
  end
end
