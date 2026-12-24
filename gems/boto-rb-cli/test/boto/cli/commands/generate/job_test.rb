# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"
require "fileutils"

class Boto::CLI::GenerateJobTest < Minitest::Test
  include GenerateCommandHelpers

  JOB_PATH = "apps/catalogo/src/jobs/send_receipt.rb"
  JOB_TEST_PATH = "apps/catalogo/test/jobs/send_receipt_test.rb"
  GEMFILE_PATH = "apps/catalogo/Gemfile"
  PLUGINS_PATH = "apps/catalogo/config/plugins.rb"

  def test_writes_the_job_with_one_param_per_field_and_its_test
    declare_jobs
    generate(%w[job catalogo send_receipt order_id:integer])

    source = read(JOB_PATH)
    assert_includes source, "class Catalogo::Jobs::SendReceipt < Boto::Job\n"
    assert_includes source, "  param :order_id, Integer\n"
    assert_includes source, "  def perform(order_id:)\n"
    assert_path_exists File.join(@dir, JOB_TEST_PATH)
  end

  def test_test_performs_the_job_with_perform_now
    declare_jobs
    generate(%w[job catalogo send_receipt order_id:integer])

    assert_includes read(JOB_TEST_PATH), "Catalogo::Jobs::SendReceipt.perform_now(order_id: 1)\n"
  end

  def test_optional_and_list_fields_keep_their_declarations
    declare_jobs
    generate(%w[job catalogo send_receipt note:string? tags:[string] --skip-tests])

    source = read(JOB_PATH)
    assert_includes source, %(  param :note, String, required: false\n)
    assert_includes source, "  param :tags, [String]\n"
    assert_includes source, "  def perform(tags:, note: nil)\n"
  end

  def test_job_without_fields_takes_no_params
    declare_jobs
    generate(%w[job catalogo send_receipt --skip-tests])

    source = read(JOB_PATH)
    refute_includes source, "param "
    assert_includes source, "  def perform\n"
  end

  def test_skip_tests_writes_no_test
    declare_jobs
    generate(%w[job catalogo send_receipt --skip-tests])

    refute_path_exists File.join(@dir, JOB_TEST_PATH)
  end

  def test_flat_project_gets_the_jobs_folder_at_its_root
    declare_jobs
    FileUtils.rm_rf(File.join(@dir, "apps/catalogo/src"))
    generate(%w[job catalogo send_receipt])

    assert_path_exists File.join(@dir, "apps/catalogo/jobs/send_receipt.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/jobs/send_receipt_test.rb")
  end

  def test_refuses_references_attachments_and_uploads
    declare_jobs
    generate(%w[schema catalogo product --skip-tests])
    %w[category:references image:attachment image:file{image/png} product:product items:[product]].each do |field|
      error = assert_raises(Boto::CLI::Error) { generate(["job", PROJECT, "send_receipt", field]) }
      assert_includes error.message, "cannot be a job param"
    end
  end

  def test_refuses_a_project_without_a_database
    add_library("dominio")

    error = assert_raises(Boto::CLI::Error) { generate(%w[job dominio send_receipt]) }
    assert_equal "job is only generated for HTTP projects with a database (dominio uses :library)", error.message
  end

  def test_reports_the_missing_gem_and_plugin_and_writes_anyway
    generate(%w[job catalogo send_receipt --skip-tests])

    assert_path_exists File.join(@dir, JOB_PATH)
    assert_includes @out.string, %(note: catalogo does not declare gem "boto-rb-jobs")
    assert_includes @out.string, "note: catalogo has no :jobs plugin"
  end

  def test_reports_nothing_when_the_gem_and_plugin_are_there
    declare_jobs
    generate(%w[job catalogo send_receipt --skip-tests])

    refute_includes @out.string, "note:"
  end

  private

  def declare_jobs
    File.write(File.join(@dir, GEMFILE_PATH), %(gem "boto-rb-jobs"\n), mode: "a")
    File.write(File.join(@dir, PLUGINS_PATH), "Boto::Plugin.configure do |plugin|\n  plugin.use :jobs\nend\n")
  end
end
