# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/styles/fakes"
require "support/styles/tailwind/src/views/_components/styled_badge"

class TailwindTest < Minitest::Test
  TAILWIND_SRC = File.expand_path("../../support/styles/tailwind/src", __dir__)
  APP_CSS = File.join(TAILWIND_SRC, "assets/application.css")
  Tailwind = Boto::Web::Tailwind
  ScopedCss = Boto::Web::ScopedCss

  def test_without_the_gem_there_is_no_tailwind
    assert_nil Tailwind.for_project(spec: StyleFakes::Specs.new(installed: false))
  end

  def test_a_gem_whose_executable_cannot_be_loaded_is_not_tailwind
    tailwind = Tailwind.for_project(spec: StyleFakes::Specs.new(installed: true),
                                    executable: -> { raise LoadError, "tailwindcss/ruby" })

    assert_nil tailwind
  end

  def test_compile_runs_the_binary_and_returns_its_output
    runner = StyleFakes::Runner.new
    tailwind = Tailwind.new(executable: "/bin/tailwind", runner:)

    assert_equal "/* compiled */\n", tailwind.compile(APP_CSS)
    assert_equal [["/bin/tailwind", "-i", APP_CSS, "-o", runner.calls.first.first[4]], File.dirname(APP_CSS)],
                 runner.calls.first
  end

  def test_minify_adds_the_flag_to_the_binary_arguments
    runner = StyleFakes::Runner.new
    Tailwind.new(executable: "/bin/tailwind", runner:, minify: true).compile(APP_CSS)

    assert_equal "--minify", runner.calls.first.first.last
  end

  def test_without_minify_the_binary_gets_no_minify_flag
    runner = StyleFakes::Runner.new
    Tailwind.new(executable: "/bin/tailwind", runner:).compile(APP_CSS)

    refute_includes runner.calls.first.first, "--minify"
  end

  def test_for_project_passes_minify_to_the_tailwind
    tailwind = Tailwind.for_project(spec: StyleFakes::Specs.new(installed: true), minify: true,
                                    executable: -> { "/bin/tailwind" })

    assert tailwind.minify
  end

  def test_a_failed_binary_raises_with_its_stderr
    tailwind = Tailwind.new(executable: "/bin/tailwind", runner: StyleFakes::Runner.new(stderr: "boom", success: false))
    error = assert_raises(Tailwind::Error) { tailwind.compile(APP_CSS) }

    assert_includes error.message, "boom"
  end

  # The real binary, when the project bundles tailwindcss-ruby; otherwise skipped.
  class RealBinaryTest < Minitest::Test
    def setup
      @tailwind = Boto::Web::Tailwind.for_project
      skip "tailwindcss-ruby is not available" unless @tailwind && File.exist?(@tailwind.executable)
    end

    def test_the_global_css_and_the_apply_of_a_component_are_compiled
      css = @tailwind.compile(APP_CSS)

      refute_includes css, "@import"
      assert_includes css, "font-weight: 700"
    end

    def test_the_apply_of_a_component_becomes_its_declarations
      css = @tailwind.compile(File.join(TAILWIND_SRC, "views/_components/styled_badge.css"))

      refute_includes css, "@apply"
      refute_includes css, "@reference"
      assert_includes css, ".badge {"
    end
  end
end
