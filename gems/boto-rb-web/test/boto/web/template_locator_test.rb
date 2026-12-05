# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class TemplateLocatorTest < Minitest::Test
  class Page < Boto::PageEndpoint; end

  # Stands in for Boto::ProjectLayout: maps the class's source file to the template it mirrors to.
  MirrorLayout = Struct.new(:paths) do
    def template_path_for(source) = paths[source]
  end

  def test_template_is_next_to_the_class_source_without_a_layout
    assert_equal __FILE__.sub(/\.rb\z/, ".html.erb"), Boto::Web::TemplateLocator.new.template(Page)
  end

  def test_template_is_the_layout_mirror_when_it_has_one
    layout = MirrorLayout.new({ __FILE__ => "/mirror/orders/show.html.erb" })

    assert_equal "/mirror/orders/show.html.erb", Boto::Web::TemplateLocator.new(layout).template(Page)
  end

  def test_template_falls_back_to_the_source_when_the_layout_has_no_mirror
    layout = MirrorLayout.new({})

    assert_equal __FILE__.sub(/\.rb\z/, ".html.erb"), Boto::Web::TemplateLocator.new(layout).template(Page)
  end

  def test_css_is_nil_when_the_stylesheet_does_not_exist
    assert_nil Boto::Web::TemplateLocator.new.css(Page)
  end

  def test_css_is_the_stylesheet_next_to_the_template_when_it_exists
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "show.css"), ".x {}")
      layout = MirrorLayout.new({ __FILE__ => File.join(dir, "show.html.erb") })

      assert_equal File.join(dir, "show.css"), Boto::Web::TemplateLocator.new(layout).css(Page)
    end
  end
end
