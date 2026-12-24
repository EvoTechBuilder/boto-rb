# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# A solution with one project that uses plugin :jobs, booted by Boto::Boot: no database at start: false, and a real
# SQLite file at start.
class JobsBootTest < Minitest::Test
  PROJECT = "shop"
  NAMESPACE = "Shop"
  JOB = "Shop::Jobs::Cleanup"

  def setup
    @root = Dir.mktmpdir("boto-jobs-boot")
    @db_path = File.join(@root, "shop.sqlite3")
    @boots = []
    write_solution
  end

  def teardown
    @boots.each(&:shutdown)
    FileUtils.remove_entry(@root)
  end

  def test_booting_without_start_needs_no_database
    app = boot.app(PROJECT, start: false, env_name: "test")

    assert_equal NAMESPACE, app.title
    refute_path_exists @db_path
  end

  def test_perform_later_writes_the_job_in_the_project_database
    boot.app(PROJECT, env_name: "test")
    pool = Boto::Database::Connections.for(Object.const_get(NAMESPACE))
    Boto::Jobs::Schema.apply(pool)

    id = Object.const_get(JOB).perform_later(days: 2)
    _columns, rows = pool.select_with_columns("SELECT job, queue, params FROM boto_jobs WHERE id = ?", [id])

    assert_equal [JOB, "mail", '{"days":2}'], rows.first
  end

  private

  def boot
    solution = Boto::Botofile.load(File.join(@root, "Botofile"))
    Boto::Boot.new(solution, root: @root, env: {}, warn_output: StringIO.new).tap { @boots << it }
  end

  def write_solution
    write("Botofile", %(solution "jobs_shop"\n\nproject "#{PROJECT}", template: :webapi\n))
    write("apps/#{PROJECT}/config/database.yml", %(test:\n  url: "sqlite://#{@db_path}"\n))
    write("apps/#{PROJECT}/config/plugins.rb", <<~RUBY)
      Boto::Plugin.configure do |plugin|
        plugin.use :jobs, queues: { default: 5, mail: 2 }
      end
    RUBY
    write("apps/#{PROJECT}/jobs/cleanup.rb", <<~RUBY)
      class Shop::Jobs::Cleanup < Boto::Job
        queue :mail
        param :days, Integer

        def perform(**) = nil
      end
    RUBY
  end

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
