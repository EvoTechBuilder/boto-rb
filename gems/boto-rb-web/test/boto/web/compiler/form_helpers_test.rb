# frozen_string_literal: true

require "test_helper"
require "support/templates/form_helpers_dish"
require "support/view_builder"

# The form helpers of a template, rewritten into HTML before the template is parsed.
class FormHelpersTest < Minitest::Test
  include ViewBuilder

  class DishSchema < Boto::Schema
    field :name, String, max: 80
    field :quantity, Integer, min: 1, required: false
  end

  class CreateDish < Boto::Endpoint
    post "/dishes"
    body DishSchema
  end

  class DishView < Boto::View
    form :dish, CreateDish

    action def save; end
  end

  OPEN = %(<%= form :dish, submit: :save do |f| %>)
  CLOSE = "<% end %>"

  def test_form_opens_with_the_submit_event_and_the_token
    assert_equal %(<form method="post" (submit.prevent)="save">) +
                 %(<input type="hidden" name="authenticity_token" [attr.value]="csrf_token">x</form>),
                 rewrite(%(#{OPEN}x#{CLOSE}))
  end

  def test_form_keeps_its_extra_attributes
    html = rewrite(%(<%= form :dish, submit: :save, class: "space-y-5" do |f| %>#{CLOSE}))

    assert_includes html, %(<form method="post" (submit.prevent)="save" class="space-y-5">)
  end

  def test_label_points_to_the_field_and_escapes_its_text
    assert_equal %(<label for="dish_name">Nome &amp; &lt;b&gt;</label>),
                 rewrite(in_form(%(<%= f.label :name, "Nome & <b>" %>)))[/<label.*<\/label>/]
  end

  def test_input_is_bound_to_the_state_of_the_field
    assert_includes rewrite(in_form(%(<%= f.input :name, class: "input" %>))),
                    %(<input name="name" id="dish_name" type="text" maxlength="80" required [(model)]="name" ) +
                    %([attr.aria-invalid]="name_error ? true : nil" aria-describedby="dish_name-error" class="input">)
  end

  def test_error_is_hidden_until_the_field_has_one
    assert_includes rewrite(in_form(%(<%= f.error :name %>))),
                    %(<p id="dish_name-error" class="boto-field-error" [hidden]="name_error.nil?"><%= name_error %></p>)
  end

  def test_error_takes_the_class_of_the_call
    assert_includes rewrite(in_form(%(<%= f.error :name, class: "error" %>))), %(class="error")
  end

  def test_errors_list_the_messages_that_are_not_of_a_field
    expected = %(<ul role="alert" [hidden]="dish_errors.empty?"><% dish_errors.each do |message| %>) +
               %(<li><%= message %></li><% end %></ul>)

    assert_includes rewrite(in_form(%(<%= f.errors %>))), expected
  end

  def test_submit_is_a_button_of_the_form
    assert_includes rewrite(in_form(%(<%= f.submit "Salvar" %>))), %(<button type="submit">Salvar</button>)
  end

  def test_a_block_inside_the_form_does_not_close_it
    html = rewrite(%(#{OPEN}<% if true %><p>a</p><% end %>#{CLOSE}))

    assert html.end_with?(%(<% if true %><p>a</p><% end %></form>))
  end

  def test_a_template_without_helpers_is_the_same_text
    source = "<p>Olá</p>\n<% if true %><%# nota %><% end %>"

    assert_equal source, rewrite(source)
  end

  def test_the_newlines_of_each_tag_are_kept
    source = "<%= form :dish,\n  submit: :save do |f| %>\n<%= f.label :name,\n  \"Nome\" %>\n#{CLOSE}\n"
    html = rewrite(source)

    assert_equal source.count("\n"), html.count("\n")
  end

  def test_the_errors_after_a_multiline_form_point_to_the_right_line
    source = "<%= form :dish,\n  submit: :save do |f| %>\n<%= f.label :name,\n  \"Nome\" %>\n<% end %>\n<% bogus %>"
    html = rewrite(source)
    error = assert_raises(Boto::Web::Compiler::Error) do
      Boto::Web::Compiler::Template.parse(html, path: "dish.html.erb")
    end

    assert_includes error.message, "dish.html.erb:6:"
  end

  def test_a_form_must_be_declared_in_the_view
    assert_refused(%(<%= form :order, submit: :save do |f| %>#{CLOSE}), "form :order is not declared")
  end

  def test_a_form_needs_a_submit_action
    assert_refused(%(<%= form :dish do |f| %>#{CLOSE}), "form needs submit:")
  end

  def test_a_form_needs_a_block
    assert_refused(%(<%= form :dish, submit: :save %>), "form needs a block")
  end

  def test_a_form_cannot_be_nested
    assert_refused(%(#{OPEN}<%= form :dish, submit: :save do |g| %>#{CLOSE}#{CLOSE}), "cannot be nested")
  end

  def test_a_form_must_be_closed
    assert_refused(OPEN, "is not closed with <% end %>")
  end

  def test_a_helper_outside_the_form_is_refused
    assert_refused(%(<%= f.label :name, "Nome" %>), "f.label is outside a form block")
  end

  def test_a_field_that_is_not_in_the_form_is_refused
    assert_refused(in_form(%(<%= f.label :foo, "Foo" %>)), "no field :foo in form :dish")
  end

  def test_an_unknown_helper_is_refused
    assert_refused(in_form(%(<%= f.bogus %>)), "f.bogus is not a form helper")
  end

  def test_an_argument_that_is_a_call_is_refused
    assert_refused(in_form(%(<%= f.label :name, Time.now %>)), "Time.now is not a literal")
  end


  def test_the_error_carries_the_file_and_the_line
    error = assert_raises(Boto::Web::Compiler::Error) do
      rewrite("#{OPEN}\n\n<%= f.label :foo, \"Foo\" %>#{CLOSE}")
    end

    assert_includes error.message, "dish.html.erb:3: no field :foo"
  end

  def test_a_form_view_renders_its_form_helpers
    html = Boto::Component.render(build_view(FormHelpersFixture::Views::Dish))

    assert_includes html, %(<form method="post")
    assert_includes html, %(name="authenticity_token")
    assert_includes html, %(for="dish_name">Nome</label>)
    assert_includes html, %(id="dish_name-error")
    assert_includes html, %(<input name="quantity" id="dish_quantity" type="number" min="1")
    assert_includes html, %(<textarea name="notes" id="dish_notes")
    assert_includes html, %(<label><input name="vegan" id="dish_vegan" type="checkbox")
    assert_includes html, %(<option value="main">Prato principal</option>)
    assert_includes html, %(<select name="supplier_id" id="dish_supplier_id")
    assert_includes html, "Salvar</button>"
  end

  private

  def rewrite(source)
    Boto::Web::Compiler::FormHelpers.rewrite(source, path: "dish.html.erb", view: DishView)
  end

  def in_form(body) = "#{OPEN}#{body}#{CLOSE}"

  def assert_refused(source, message)
    error = assert_raises(Boto::Web::Compiler::Error) { rewrite(source) }

    assert_includes error.message, message
  end
end
