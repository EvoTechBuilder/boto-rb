# frozen_string_literal: true

require "test_helper"
require_relative "../../support/jobs_project"
require "fileutils"
require "open3"
require "rbconfig"

# Each order of loading runs in a process of its own: the job classes and the storage helpers are global.
class StorageHelpersTest < Minitest::Test
  JOB_CLASSES = %w[Boto::Job Boto::Job::Tasklet Boto::Job::ItemReader Boto::Job::ItemProcessor Boto::Job::ItemWriter].freeze
  CHECK = "puts #{JOB_CLASSES.inspect}.all? { |name| Object.const_get(name).include?(Boto::Storage::Helpers) }".freeze

  def setup
    @dir = JobsProject.project_dir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_storage_loaded_after_the_job_classes_reaches_them_through_the_plugin
    assert_equal "true", run_script("Boto::Job; require 'boto/storage'; #{attach_code}; #{CHECK}")
  end

  def test_storage_loaded_before_the_job_classes_reaches_them
    assert_equal "true", run_script("require 'boto/storage'; Boto::Job; #{attach_code}; #{CHECK}")
  end

  def test_jobs_have_no_storage_helpers_without_the_storage_gem
    assert_equal "nil", run_script("Boto::Job; #{attach_code}; p defined?(Boto::Storage::Helpers)")
  end

  private

  def attach_code
    <<~RUBY
      plugin = Boto::Plugins::Jobs.new(env_name: "test", project_dir: #{@dir.inspect})
      plugin.attach(Data.define(:title).new(title: "StorageOrderShop"))
    RUBY
  end

  def run_script(code)
    script = "require 'boto/jobs'; Object.const_set('StorageOrderShop', Module.new); #{code}"
    out, status = Open3.capture2e(RbConfig.ruby, "-e", script)
    assert_predicate status, :success?, out
    out.strip
  end
end
