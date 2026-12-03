# frozen_string_literal: true

require "open3"

# Lists English pages without a pt-BR twin and English pages newer than their twin. Only reports.
class TranslationCheck
  SKIPPED = %w[_site vendor _tutorial pt-BR].freeze
  FRONT_MATTER = /\A---\n(.*?)^---/m
  ENGLISH = /^lang:\s*en\s*$/
  TWIN_DIR = "pt-BR"

  Report = Struct.new(:pages, :untranslated, :outdated) do
    def summary
      "#{pages.size} pages, #{untranslated.size} untranslated, #{outdated.size} outdated"
    end

    def lines
      [summary, *section("Untranslated", untranslated), *section("Outdated", outdated)]
    end

    private

    def section(title, items)
      return [] if items.empty?

      ["", "#{title}:", *items.map { |item| "  - #{item}" }]
    end
  end

  # commit_time: lambda(relative_path) -> Integer or nil (nil = never committed).
  # clock: lambda -> Integer, the time used for files without a commit.
  def initialize(site_dir:, commit_time:, clock: -> { Time.now.to_i })
    @site_dir = site_dir
    @commit_time = commit_time
    @clock = clock
  end

  def report
    pages = english_pages
    untranslated = pages.reject { |page| File.file?(twin_path(page)) }
    outdated = (pages - untranslated).select { |page| outdated?(page) }
    Report.new(pages, untranslated, outdated)
  end

  def english_pages
    Dir.glob("**/*.md", base: @site_dir).sort.select { |page| english_page?(page) }
  end

  private

  def english_page?(page)
    return false if SKIPPED.any? { |dir| page.start_with?("#{dir}/") }

    front_matter = File.read(File.join(@site_dir, page))[FRONT_MATTER, 1].to_s
    front_matter.match?(ENGLISH)
  end

  def twin_path(page) = File.join(@site_dir, TWIN_DIR, page)

  def outdated?(page)
    time_of(page) > time_of(File.join(TWIN_DIR, page))
  end

  def time_of(page) = @commit_time.call(page) || @clock.call
end

# Date of the last commit that touched a file, read from git in the site directory.
class GitCommitTime
  def initialize(site_dir:)
    @site_dir = site_dir
  end

  def call(page)
    output, status = Open3.capture2("git", "log", "-1", "--format=%ct", "--", page, chdir: @site_dir)
    return unless status.success? && !output.strip.empty?

    output.strip.to_i
  end
end

if $PROGRAM_NAME == __FILE__
  site_dir = File.expand_path("..", __dir__)
  check = TranslationCheck.new(site_dir: site_dir, commit_time: GitCommitTime.new(site_dir: site_dir))
  puts check.report.lines
  exit 0
end
