# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/kit_helper"
require "support/styles/fakes"

class Boto::Web::KitStylesheetTest < Minitest::Test
  include KitHelper

  Stylesheet = Boto::Web::Stylesheet
  Tailwind = Boto::Web::Tailwind
  Kit = Boto::Web::UI::Kit
  PROJECT_CSS = File.expand_path("../../support/styles/project/src/assets/application.css", __dir__)
  TAILWIND_CSS = File.expand_path("../../support/styles/tailwind/src/assets/application.css", __dir__)
  TAILWIND_SRC = File.dirname(File.dirname(TAILWIND_CSS))
  NO_COMPONENTS = Boto::Web::Registry.new(components: [], views: [])

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def build(app_css: PROJECT_CSS, kits: [testkit_kit], tailwind: nil, source_root: nil)
    path = Stylesheet.build(app_css:, registry: NO_COMPONENTS, out_dir: @dir, tailwind:, kits:, source_root:)
    File.read(path, encoding: Encoding::UTF_8)
  end

  def tailwind_with(runner) = Tailwind.new(executable: "/bin/tailwind", runner:)

  def input = File.read(File.join(@dir, "input.css"), encoding: Encoding::UTF_8)

  def test_without_tailwind_the_kit_css_comes_first_so_the_project_overrides_it
    kit_css = File.read(testkit_kit.app_css, encoding: Encoding::UTF_8)

    assert_equal [kit_css, File.read(PROJECT_CSS, encoding: Encoding::UTF_8)].join("\n"), build
  end

  def test_without_kits_the_stylesheet_is_the_project_css_alone
    assert_equal File.read(PROJECT_CSS, encoding: Encoding::UTF_8), build(kits: [])
  end

  def test_a_kit_css_that_needs_tailwind_without_the_gem_names_the_kit_and_its_gem
    root = File.join(@dir, "broken")
    FileUtils.mkdir_p(File.join(root, "src/assets"))
    File.write(File.join(root, "src/assets/application.css"), ".x { @apply font-bold; }\n")
    kit = Kit.new(name: :broken, prefix: nil, root:, gem_name: "boto-ui-broken")

    error = assert_raises(Stylesheet::Error) { build(kits: [kit]) }

    assert_includes error.message, "UI kit :broken (gem boto-ui-broken"
    assert_includes error.message, 'gem "tailwindcss-ruby"'
  end

  def test_with_tailwind_the_kit_css_and_its_source_go_after_the_project_import
    runner = StyleFakes::Runner.new
    build(app_css: TAILWIND_CSS, tailwind: tailwind_with(runner), source_root: TAILWIND_SRC)
    import_at = input.index('@import "tailwindcss";')
    kit_at = input.index(".tk-card")

    assert_operator import_at, :<, kit_at
    assert_operator kit_at, :<, input.index(%(@source "#{KitHelper::TESTKIT_ROOT}/src";))
    assert_equal File.join(@dir, "input.css"), runner.calls.first.first[2]
    assert_equal @dir, runner.calls.first.last
  end

  def test_with_tailwind_the_project_source_folder_is_added_for_its_views
    build(app_css: TAILWIND_CSS, tailwind: tailwind_with(StyleFakes::Runner.new), source_root: TAILWIND_SRC)

    assert_includes input, %(@source "#{TAILWIND_SRC}";)
  end

  def test_with_tailwind_a_relative_path_of_the_project_css_is_made_absolute
    build(app_css: TAILWIND_CSS, tailwind: tailwind_with(StyleFakes::Runner.new))
    views = File.expand_path("../views", File.dirname(TAILWIND_CSS))

    assert_includes input, %(@source "#{views}";)
    refute_includes input, %(@source "../views")
  end

  def test_with_tailwind_and_no_project_css_the_kit_css_is_the_whole_input
    build(app_css: nil, tailwind: tailwind_with(StyleFakes::Runner.new))

    assert_includes input, ".tk-card"
    refute_includes input, "@import"
  end
end
