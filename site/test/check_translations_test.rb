# frozen_string_literal: true

require "test_helper"
require_relative "../script/check_translations"

class TranslationCheckTest < Minitest::Test
  NOW = 1_000

  def setup
    @site = Dir.mktmpdir
    @times = {}
  end

  def teardown
    FileUtils.remove_entry(@site)
  end

  def write(relative, lang: "en")
    path = File.join(@site, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "---\ntitle: Page\nlang: #{lang}\npermalink: /page/\n---\n\nBody\n")
  end

  def check
    TranslationCheck.new(site_dir: @site, commit_time: ->(page) { @times[page] }, clock: -> { NOW })
  end

  def test_fully_translated_and_up_to_date
    write("guide/x.md")
    write("pt-BR/guide/x.md", lang: "pt-BR")
    @times = { "guide/x.md" => 100, "pt-BR/guide/x.md" => 200 }

    report = check.report

    assert_equal ["guide/x.md"], report.pages
    assert_empty report.untranslated
    assert_empty report.outdated
    assert_equal "1 pages, 0 untranslated, 0 outdated", report.summary
  end

  def test_page_without_twin_is_untranslated
    write("guide/x.md")

    assert_equal ["guide/x.md"], check.report.untranslated
  end

  def test_english_newer_than_twin_is_outdated
    write("guide/x.md")
    write("pt-BR/guide/x.md", lang: "pt-BR")
    @times = { "guide/x.md" => 300, "pt-BR/guide/x.md" => 200 }

    assert_equal ["guide/x.md"], check.report.outdated
  end

  def test_english_without_commit_counts_as_now
    write("guide/x.md")
    write("pt-BR/guide/x.md", lang: "pt-BR")
    @times = { "pt-BR/guide/x.md" => 200 }

    assert_equal ["guide/x.md"], check.report.outdated
  end

  def test_twin_without_commit_counts_as_now
    write("guide/x.md")
    write("pt-BR/guide/x.md", lang: "pt-BR")
    @times = { "guide/x.md" => 300 }

    assert_empty check.report.outdated
  end

  def test_skips_tutorial_site_vendor_twins_and_non_english_pages
    write("_tutorial/01.md")
    write("_site/index.md")
    write("vendor/readme.md")
    write("guide/pt.md", lang: "pt-BR")
    write("pt-BR/guide/x.md", lang: "pt-BR")

    assert_empty check.english_pages
  end

  def test_summary_lists_untranslated_and_outdated
    write("guide/x.md")
    write("guide/y.md")
    write("pt-BR/guide/y.md", lang: "pt-BR")
    @times = { "guide/y.md" => 300, "pt-BR/guide/y.md" => 200 }

    assert_equal [
      "2 pages, 1 untranslated, 1 outdated",
      "",
      "Untranslated:",
      "  - guide/x.md",
      "",
      "Outdated:",
      "  - guide/y.md"
    ], check.report.lines
  end
end
