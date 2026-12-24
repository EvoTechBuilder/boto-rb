# frozen_string_literal: true

require "test_helper"
require "support/preview/page"
require "support/view_builder"
require "support/kit_helper"
require "tmpdir"

# Boto::Component.render: the template's HTML for tests, with no app, server or secret key.
class Boto::Web::TemplatePreviewTest < Minitest::Test
  include ViewBuilder
  include KitHelper

  def test_renders_the_template_with_the_instance_state
    page = build_view(PreviewProject::Views::Page)
    page.bump

    assert_includes Boto::Component.render(page), "<p>Count: 1</p>"
  end

  def test_renders_a_child_component_of_the_same_project
    html = Boto::Component.render(build_view(PreviewProject::Views::Page))

    assert_includes html, '<preview-tag data-component="PreviewProject::Components::Tag"'
    assert_includes html, "<span>new</span>"
  end

  def test_renders_a_kit_component_with_the_kit_template
    mount_testkit

    html = Boto::Component.render(Boto::UI::Testkit::Components::Tag.build(tone: "warning"))

    assert_includes html, %(data-tone="warning")
  end

  def test_an_anonymous_class_is_refused
    klass = Class.new(Boto::Component)

    error = assert_raises(ArgumentError) { Boto::Component.render(klass.build) }
    assert_match "render needs a named class", error.message
  end

  def test_finds_the_template_through_the_solution_layout
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Botofile"), %(solution "loja"\nproject "mirrored", template: :web\n))
      endpoint = write(root, "apps/mirrored/src/endpoints/home/index.rb", <<~RUBY)
        module Mirrored
          module Home
            class Index < Boto::Endpoint
              get "/"
            end
          end
        end
      RUBY
      view = write(root, "apps/mirrored/src/views/home/index.rb", <<~RUBY)
        module Mirrored
          module Views
            module Home
              class Index < Boto::View
                self.endpoint = Mirrored::Home::Index
              end
            end
          end
        end
      RUBY
      write(root, "apps/mirrored/src/views/home/index.html.erb", "<p>From views</p>")
      load endpoint
      load view

      assert_includes Boto::Component.render(build_view(Mirrored::Views::Home::Index)), "<p>From views</p>"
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
