# frozen_string_literal: true

require "test_helper"

class DirectivesTest < Minitest::Test
  Directives = Boto::Web::Compiler::Directives
  Directive = Directives::Directive
  Static = Directives::Static
  Error = Boto::Web::Compiler::Error

  def tag_of(html, line: 1)
    Directives.split(html, path: "page.html.erb", line:).find { it.is_a?(Directives::Tag) }
  end

  def attribute_of(html) = tag_of(html).attributes.first

  def test_split_keeps_the_text_around_the_tags
    pieces = Directives.split('<p class="a">x</p>', path: "page.html.erb", line: 1)

    assert_equal ["x</p>"], pieces.grep(String)
    assert_equal "p", pieces.first.name
  end

  def test_double_and_single_quoted_static_values
    assert_equal Static.new(name: "href", value: "/x"), attribute_of(%(<a href="/x">))
    assert_equal Static.new(name: "title", value: "it&quot;s"), attribute_of(%(<a title='it"s'>))
  end

  def test_a_bare_attribute_is_true
    assert_equal Static.new(name: "required", value: true), attribute_of("<input required>")
  end

  def test_event_with_modifiers
    event = attribute_of(%(<input (keyup.enter)="apply_coupon">))
    assert_equal Directive.new(kind: :event, name: "keyup", modifiers: ["enter"], source: "apply_coupon", handler: nil),
                 event

    debounced = attribute_of(%(<input (input.debounce.300)="query = event.value">))
    assert_equal %w[debounce 300], debounced.modifiers
  end

  def test_property_and_attribute_bindings
    assert_equal :property, attribute_of(%(<button [disabled]="items.empty?">)).kind
    assert_equal "disabled", attribute_of(%(<button [disabled]="items.empty?">)).name

    attr = attribute_of(%(<button [attr.aria-expanded]="open">))
    assert_equal [:attribute, "aria-expanded", "open"], [attr.kind, attr.name, attr.source]
  end

  def test_class_and_style_bindings
    assert_equal [:class, "active"], attribute_of(%(<p [class.active]="open">)).then { [it.kind, it.name] }
    assert_equal [:style, "width"], attribute_of(%(<p [style.width]="w">)).then { [it.kind, it.name] }

    map = attribute_of(%(<p [class]="{ 'a' => c }">))
    assert_equal [:class_map, nil, "{ 'a' => c }"], [map.kind, map.name, map.source]
  end

  def test_model_and_track
    model = attribute_of(%(<input [(model)]="coupon">))
    assert_equal [:model, "coupon"], [model.kind, model.source]

    track = attribute_of(%(<p [track]="item.id">))
    assert_equal [:track, "item.id"], [track.kind, track.source]
  end

  def test_animate_and_hook_are_static_attributes
    assert_equal Static.new(name: "data-enter", value: "slide-in"), attribute_of(%(<aside animate.enter="slide-in">))
    assert_equal Static.new(name: "data-leave", value: "fade"), attribute_of(%(<aside animate.leave="fade">))
    assert_equal Static.new(name: "data-hook", value: "chart"), attribute_of(%(<canvas hook="chart">))
  end

  def test_a_semicolon_in_an_event_is_an_error
    error = assert_raises(Error) do
      Directives.split(%(<p>\n<button (click)="a = 1; b = 2">), path: "page.html.erb", line: 1)
    end

    assert_includes error.message, "page.html.erb:2:"
  end

  def test_tag_line_counts_the_newlines_before_it
    assert_equal 3, Directives.split("a\n\n<p>", path: "page.html.erb", line: 1).grep(Directives::Tag).first.line
  end
end
