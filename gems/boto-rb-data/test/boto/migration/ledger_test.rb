# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class LedgerTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir("boto-ledger")
    @pool = FilePool.open(File.join(@tmp, "app.db"))
    @ledger = Boto::Migration::Ledger.new(@pool)
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_applied_reads_nothing_and_creates_no_table_before_prepare
    assert_equal [], @ledger.applied
    refute SchemaProbe.table?(@pool, :schema_migrations)
  end

  def test_prepare_creates_the_table_with_the_layout_of_earlier_versions
    @ledger.prepare

    assert_equal ["varchar(255)", false, true],
                 SchemaProbe.column_info(@pool, :schema_migrations, :filename).values_at(:db_type, :null, :primary_key)
    assert_equal [:filename], @pool.schema.columns(:schema_migrations).map(&:name)
  end

  # Each boot prepares again, and PostgreSQL answers a repeated CREATE TABLE IF NOT EXISTS with a NOTICE in the log.
  def test_prepare_sends_no_create_when_the_table_exists
    @ledger.prepare
    statements = []
    @pool.instrument { |sql, _seconds| statements << sql }
    @ledger.prepare

    assert_empty statements.grep(/CREATE TABLE/)
  end

  def test_record_and_forget_keep_the_names_sorted
    @ledger.prepare
    @ledger.record("20260102_b.rb")
    @ledger.record("20260101_a.rb")

    assert_equal ["20260101_a.rb", "20260102_b.rb"], @ledger.applied

    @ledger.forget("20260101_a.rb")

    assert_equal ["20260102_b.rb"], @ledger.applied
  end

  def test_a_custom_table_keeps_its_own_rows
    custom = Boto::Migration::Ledger.new(@pool, table: :tool_migrations)
    custom.prepare
    custom.record("20260101_a.rb")

    assert_equal ["20260101_a.rb"], custom.applied
    assert_equal [], @ledger.applied
    refute SchemaProbe.table?(@pool, :schema_migrations)
  end

  def test_prepare_twice_keeps_the_rows
    @ledger.prepare
    @ledger.record("20260101_a.rb")

    @ledger.prepare

    assert_equal ["20260101_a.rb"], @ledger.applied
  end
end
