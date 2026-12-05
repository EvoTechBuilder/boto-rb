# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/styles/fakes"
require "support/styles/project/src/views/_components/styled_cart"
require "support/styles/project/src/views/_components/styled_plain"
require "support/styles/project/src/views/orders/styled_order_show"
require "support/styles/tailwind/src/views/_components/styled_badge"

class StylesheetTest < Minitest::Test
  PROJECT = File.expand_path("../../support/styles/project/src", __dir__)
  APP_CSS = File.join(PROJECT, "assets/application.css")
  REGISTRY = Boto::Web::Registry.new(components: [StyledCart, StyledPlain], views: [StyledOrderShow])
  BADGE_REGISTRY = Boto::Web::Registry.new(components: [StyledBadge])
  Stylesheet = Boto::Web::Stylesheet
  ScopedCss = Boto::Web::ScopedCss
  Tailwind = Boto::Web::Tailwind

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def build(app_css: APP_CSS, registry: REGISTRY, tailwind: nil)
    path = Stylesheet.build(app_css:, registry:, out_dir: @dir, tailwind:)
    File.read(path, encoding: Encoding::UTF_8)
  end

  def test_without_tailwind_the_global_css_comes_first_then_the_scoped_ones_by_name
    css = build

    assert css.start_with?(File.read(APP_CSS, encoding: Encoding::UTF_8))
    assert_includes css, ".cart[#{ScopedCss.attribute(StyledCart)}] {"
    assert_includes css, ".order[#{ScopedCss.attribute(StyledOrderShow)}] {"
    assert_operator css.index(".cart["), :<, css.index(".order[")
  end

  def test_a_class_without_css_adds_no_block
    refute_includes build, ScopedCss.scope_id(StyledPlain)
  end

  def test_without_a_project_stylesheet_only_the_scoped_css_is_written
    css = build(app_css: nil)

    assert_includes css, ".cart[#{ScopedCss.attribute(StyledCart)}] {"
    refute_includes css, File.read(APP_CSS, encoding: Encoding::UTF_8)
  end

  def test_the_output_is_written_as_utf8_in_the_out_dir
    path = Stylesheet.build(app_css: APP_CSS, registry: REGISTRY, out_dir: @dir)

    assert_equal File.join(@dir, Stylesheet::FILE), path
    assert_includes File.read(path, encoding: Encoding::UTF_8), 'content: "ação";'
  end

  def test_apply_without_the_gem_raises_with_the_fix
    error = assert_raises(Stylesheet::Error) { build(registry: BADGE_REGISTRY) }

    assert_includes error.message, 'gem "tailwindcss-ruby"'
    assert_includes error.message, "boto bundle"
  end

  def test_an_import_of_tailwind_in_the_global_css_without_the_gem_raises
    app_css = File.join(@dir, "application.css")
    File.write(app_css, %(@import "tailwindcss";\n))

    assert_raises(Stylesheet::Error) { build(app_css:) }
  end

  def test_with_tailwind_each_file_goes_through_the_binary_with_its_folder_as_cwd
    runner = StyleFakes::Runner.new
    tailwind = Tailwind.for_project(spec: StyleFakes::Specs.new(installed: true), runner:,
                                    executable: -> { "/bin/tailwind" })
    css = build(tailwind:)

    assert_equal 3, runner.calls.size
    assert_equal APP_CSS, runner.calls.first.first[2]
    assert_equal ["/bin/tailwind", "-i", APP_CSS, "-o"], runner.calls.first.first.first(4)
    assert_equal File.dirname(APP_CSS), runner.calls.first.last
    assert_equal 3, css.scan("/* compiled */").size
  end

  def test_with_tailwind_the_apply_of_a_component_is_compiled
    runner = StyleFakes::Runner.new
    tailwind = Tailwind.new(executable: "/bin/tailwind", runner:)
    css = build(registry: BADGE_REGISTRY, tailwind:)

    refute_includes css, "@apply"
    assert_equal 2, runner.calls.size
    assert_includes css, "/* compiled */"
  end
end
