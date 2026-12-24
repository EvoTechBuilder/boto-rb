# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateStepTest < Minitest::Test
  include GenerateCommandHelpers

  STEP_PATH = "apps/catalogo/src/steps/invoice_orders.rb"
  READER_PATH = "apps/catalogo/src/readers/invoice_orders.rb"
  PROCESSOR_PATH = "apps/catalogo/src/processors/invoice_orders.rb"
  WRITER_PATH = "apps/catalogo/src/writers/invoice_orders.rb"
  PROCESSOR_TEST_PATH = "apps/catalogo/test/processors/invoice_orders_test.rb"
  PLUGINS_PATH = "apps/catalogo/config/plugins.rb"

  def test_writes_the_step_and_its_three_parts
    declare_jobs
    generate(%w[step catalogo invoice_orders])

    [STEP_PATH, READER_PATH, PROCESSOR_PATH, WRITER_PATH, PROCESSOR_TEST_PATH].each do |path|
      assert_path_exists File.join(@dir, path)
    end
  end

  def test_step_chunks_and_names_its_parts
    declare_jobs
    generate(%w[step catalogo invoice_orders --skip-tests])

    source = read(STEP_PATH)
    assert_includes source, "class Catalogo::Steps::InvoiceOrders < Boto::Job::Step\n"
    assert_includes source, "  chunk 500\n"
    assert_includes source, "  reader Catalogo::Readers::InvoiceOrders\n"
    assert_includes source, "  processor Catalogo::Processors::InvoiceOrders\n"
    assert_includes source, "  writer Catalogo::Writers::InvoiceOrders\n"
  end

  def test_parts_have_the_base_class_of_their_role
    declare_jobs
    generate(%w[step catalogo invoice_orders --skip-tests])

    assert_includes read(READER_PATH), "class Catalogo::Readers::InvoiceOrders < Boto::Job::PagingReader\n"
    assert_includes read(READER_PATH), "  def page(after:, limit:)\n"
    assert_includes read(PROCESSOR_PATH), "class Catalogo::Processors::InvoiceOrders < Boto::Job::ItemProcessor\n"
    assert_includes read(WRITER_PATH), "class Catalogo::Writers::InvoiceOrders < Boto::Job::ItemWriter\n"
  end

  def test_processor_test_checks_the_item_comes_back
    declare_jobs
    generate(%w[step catalogo invoice_orders])

    source = read(PROCESSOR_TEST_PATH)
    assert_includes source, "class Catalogo::Processors::InvoiceOrdersTest < Minitest::Test\n"
    assert_includes source, "processor = Catalogo::Processors::InvoiceOrders.new({})\n"
  end

  def test_skip_tests_writes_no_test
    declare_jobs
    generate(%w[step catalogo invoice_orders --skip-tests])

    refute_path_exists File.join(@dir, PROCESSOR_TEST_PATH)
  end

  def test_refuses_fields
    error = assert_raises(Boto::CLI::Error) { generate(%w[step catalogo invoice_orders name:string]) }
    assert_equal "step takes no fields", error.message
  end

  def test_refuses_a_project_without_a_database
    add_library("dominio")

    error = assert_raises(Boto::CLI::Error) { generate(%w[step dominio invoice_orders]) }
    assert_equal "step is only generated for HTTP projects with a database (dominio uses :library)", error.message
  end

  def test_reports_the_missing_plugin
    generate(%w[step catalogo invoice_orders --skip-tests])

    assert_includes @out.string, "note: catalogo has no :jobs plugin"
  end

  def test_flat_project_gets_the_steps_folders_at_its_root
    declare_jobs
    FileUtils.rm_rf(File.join(@dir, "apps/catalogo/src"))
    generate(%w[step catalogo invoice_orders])

    assert_path_exists File.join(@dir, "apps/catalogo/steps/invoice_orders.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/processors/invoice_orders.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/processors/invoice_orders_test.rb")
  end

  private

  def declare_jobs
    File.write(File.join(@dir, "apps/catalogo/Gemfile"), %(gem "boto-rb-jobs"\n), mode: "a")
    File.write(File.join(@dir, PLUGINS_PATH), "Boto::Plugin.configure do |plugin|\n  plugin.use :jobs\nend\n")
  end
end
