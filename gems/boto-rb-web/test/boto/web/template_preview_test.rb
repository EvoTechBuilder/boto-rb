# frozen_string_literal: true

require "test_helper"
require "support/preview/page"

# Boto::Component.render: the template's HTML for tests, with no app, server or secret key.
class Boto::Web::TemplatePreviewTest < Minitest::Test
  def test_renders_the_template_with_the_instance_state
    page = PreviewProject::Views::Page.build
    page.bump

    assert_includes Boto::Component.render(page), "<p>Count: 1</p>"
  end

  def test_renders_a_child_component_of_the_same_project
    html = Boto::Component.render(PreviewProject::Views::Page.build)

    assert_includes html, '<preview-tag data-component="PreviewProject::Components::Tag"'
    assert_includes html, "<span>new</span>"
  end

  def test_an_anonymous_class_is_refused
    klass = Class.new(Boto::Component)

    error = assert_raises(ArgumentError) { Boto::Component.render(klass.build) }
    assert_match "render needs a named class", error.message
  end
end
