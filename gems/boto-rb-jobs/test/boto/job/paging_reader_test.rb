# frozen_string_literal: true

require "test_helper"
require_relative "../../support/batch_drain"

class PagingReaderTest < Minitest::Test
  # Serves the rows past `after`, as a project's page would, and records each query.
  def reader_over(rows, size: 2)
    queries = []
    klass = Class.new(Boto::Job::PagingReader) do
      page_size size
      define_method(:page) do |after:, limit:|
        queries << after
        rows.select { |row| after.nil? || row[:id] > after }.first(limit)
      end
    end
    [klass.new({}), queries]
  end

  def rows(count) = (1..count).map { { id: it } }

  def test_no_rows_means_one_query_and_no_items
    reader, queries = reader_over([])

    reader.open(nil)

    assert_empty BatchDrain.call(reader)
    assert_equal [nil], queries
  end

  def test_a_single_row_shorter_than_the_limit_stops_without_another_query
    reader, queries = reader_over(rows(1))

    reader.open(nil)

    assert_equal [{ id: 1 }], BatchDrain.call(reader)
    assert_equal [nil], queries
  end

  def test_exactly_one_full_page_asks_once_more_to_find_the_end
    reader, queries = reader_over(rows(2))

    reader.open(nil)

    assert_equal [{ id: 1 }, { id: 2 }], BatchDrain.call(reader)
    assert_equal [nil, 2], queries
  end

  def test_several_pages_come_in_order_and_stop_at_the_short_one
    reader, queries = reader_over(rows(5))

    reader.open(nil)

    assert_equal rows(5), BatchDrain.call(reader)
    assert_equal [nil, 2, 4], queries
  end

  def test_the_checkpoint_is_the_id_of_the_last_item_read
    reader, = reader_over(rows(5))
    reader.open(nil)

    reader.read
    reader.read
    reader.read

    assert_equal({ "after" => 3 }, reader.checkpoint)
  end

  def test_a_reader_resumes_from_a_checkpoint_in_the_middle
    first, = reader_over(rows(5))
    first.open(nil)
    3.times { first.read }
    checkpoint = JSON.parse(JSON.generate(first.checkpoint))
    resumed, queries = reader_over(rows(5))

    resumed.open(checkpoint)

    assert_equal [{ id: 4 }, { id: 5 }], BatchDrain.call(resumed)
    assert_equal [3, 5], queries
  end

  def test_an_item_read_but_not_delivered_is_not_in_the_checkpoint
    reader, = reader_over(rows(3))
    reader.open(nil)
    reader.read

    assert_equal({ "after" => 1 }, reader.checkpoint)
  end

  def test_a_page_that_ignores_after_is_an_error_not_a_loop
    reader = Class.new(Boto::Job::PagingReader) do
      page_size 2
      def page(**) = [{ id: 1 }, { id: 2 }]
    end.new({})
    reader.open(nil)

    error = assert_raises(Boto::Job::PagingReader::PageError) { BatchDrain.call(reader) }
    assert_includes error.message, "order page by id"
  end

  def test_an_item_without_an_id_is_an_error
    reader = Class.new(Boto::Job::PagingReader) do
      def page(**) = [Object.new]
    end.new({})
    reader.open(nil)

    assert_raises(Boto::Job::PagingReader::PageError) { reader.read }
  end

  def test_an_object_with_an_id_method_is_paged_by_it
    reader = Class.new(Boto::Job::PagingReader) do
      page_size 5
      def page(after:, **) = after.nil? ? [Struct.new(:id).new(7)] : []
    end.new({})
    reader.open(nil)

    assert_equal 7, reader.read.id
    assert_equal({ "after" => 7 }, reader.checkpoint)
  end

  def test_page_must_be_written_by_the_project
    error = assert_raises(NotImplementedError) { Boto::Job::PagingReader.new({}).page(after: nil, limit: 1) }

    assert_includes error.message, "Boto::Job::PagingReader must implement page"
  end

  def test_page_size_defaults_to_500_and_refuses_a_bad_value
    assert_equal 500, Boto::Job::PagingReader.page_size
    assert_raises(ArgumentError) { Class.new(Boto::Job::PagingReader) { page_size 0 } }
    assert_raises(ArgumentError) { Class.new(Boto::Job::PagingReader) { page_size "10" } }
  end

  def test_a_subclass_inherits_the_page_size_of_its_parent
    parent = Class.new(Boto::Job::PagingReader) { page_size 7 }
    child = Class.new(parent)

    assert_equal 7, child.page_size
  end
end
