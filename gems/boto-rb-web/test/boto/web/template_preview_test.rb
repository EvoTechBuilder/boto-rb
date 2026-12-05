# frozen_string_literal: true

require "test_helper"
require "support/preview/page"
require "tmpdir"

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

  def test_finds_the_template_through_the_solution_layout
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Botofile"), %(solution "loja"\nproject "mirrored", template: :web\n))
      page = write(root, "apps/mirrored/src/endpoints/home/index.rb", <<~RUBY)
        module Mirrored
          module Home
            class Index < Boto::PageEndpoint
              get "/"
            end
          end
        end
      RUBY
      write(root, "apps/mirrored/src/views/home/index.html.erb", "<p>From views</p>")
      load page

      assert_includes Boto::Component.render(Mirrored::Home::Index.build), "<p>From views</p>"
    ensure
      Object.send(:remove_const, :Mirrored) if Object.const_defined?(:Mirrored)
    end
  end

  private

  def write(root, relative, content)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    path
  end
end
