# frozen_string_literal: true

require "test_helper"
require "stringio"
require_relative "../../support/batch_drain"

class CsvReaderTest < Minitest::Test
  # A source that reads `contents` each time it is opened, so a test can change the file between runs.
  def reader_over(contents, **)
    klass = Class.new(Boto::Job::CsvReader)
    klass.csv(**)
    klass.define_method(:source) { StringIO.new(contents) }
    klass.new({})
  end

  def test_each_record_is_a_hash_of_texts_with_headers
    reader = reader_over(+"id,name\n1,Ana\n2,Bia\n")

    reader.open(nil)

    assert_equal [{ "id" => "1", "name" => "Ana" }, { "id" => "2", "name" => "Bia" }], BatchDrain.call(reader)
  end

  def test_each_record_is_an_array_without_headers
    reader = reader_over(+"1,Ana\n2,Bia\n", headers: false)

    reader.open(nil)

    assert_equal [%w[1 Ana], %w[2 Bia]], BatchDrain.call(reader)
  end

  def test_a_semicolon_separator_is_passed_to_the_csv_parser
    reader = reader_over(+"id;name\n1;Ana\n", col_sep: ";")

    reader.open(nil)

    assert_equal [{ "id" => "1", "name" => "Ana" }], BatchDrain.call(reader)
  end

  def test_quoted_fields_with_commas_and_newlines_are_one_record
    reader = reader_over(+%(id,note\n1,"a, b\nc"\n2,"d ""e"""\n))

    reader.open(nil)

    assert_equal [{ "id" => "1", "note" => "a, b\nc" }, { "id" => "2", "note" => 'd "e"' }], BatchDrain.call(reader)
  end

  def test_blank_lines_are_skipped
    reader = reader_over(+"id,name\n\n1,Ana\n\n\n2,Bia\n")

    reader.open(nil)

    assert_equal 2, BatchDrain.call(reader).size
  end

  def test_utf8_accents_come_through_intact
    reader = reader_over(+"nome,cidade\nJoão,São Paulo\n")

    reader.open(nil)

    assert_equal [{ "nome" => "João", "cidade" => "São Paulo" }], BatchDrain.call(reader)
  end

  def test_an_unknown_option_is_refused_by_the_csv_parser_on_open
    reader = reader_over(+"a\n1\n", no_such_option: 1)

    assert_raises(ArgumentError) { reader.open(nil) }
  end

  def test_a_malformed_line_raises_the_csv_error
    reader = reader_over(+%(id,name\n1,"unclosed\n))

    reader.open(nil)

    assert_raises(CSV::MalformedCSVError) { BatchDrain.call(reader) }
  end

  def test_the_checkpoint_counts_records_and_digests_the_header_and_their_raw_text
    reader = reader_over(+"id,name\n1,Ana\n2,Bia\n")
    reader.open(nil)
    reader.read

    expected = Digest::SHA256.hexdigest("id\0name1,Ana\n")
    assert_equal({ "rows" => 1, "digest" => expected }, reader.checkpoint)
  end

  def test_the_checkpoint_is_nil_before_open
    assert_nil reader_over(+"a\n").checkpoint
  end

  def test_resuming_at_every_position_gives_the_rest_of_the_records
    text = +%(id,name\n1,Ana\n2,"Bia\nB"\n\n3,João\n4,Caio\n)
    all = BatchDrain.call(reader_over(text.dup).tap { it.open(nil) })

    all.size.times do |position|
      first = reader_over(text.dup)
      first.open(nil)
      position.times { first.read }
      resumed = reader_over(text.dup)
      resumed.open(JSON.parse(JSON.generate(first.checkpoint)))

      assert_equal all.drop(position), BatchDrain.call(resumed), "resuming after #{position} records"
    end
  end

  def test_a_changed_record_before_the_checkpoint_is_refused
    contents = +"id,name\n1,Ana\n2,Bia\n3,Caio\n"
    first = reader_over(contents.dup)
    first.open(nil)
    2.times { first.read }
    checkpoint = first.checkpoint
    contents.sub!("Ana", "Ane")

    assert_raises(Boto::Job::SourceChanged) { reader_over(contents).open(checkpoint) }
  end

  def test_a_changed_record_after_the_checkpoint_is_read_as_it_is_now
    contents = +"id,name\n1,Ana\n2,Bia\n3,Caio\n"
    first = reader_over(contents.dup)
    first.open(nil)
    first.read
    checkpoint = first.checkpoint
    contents.sub!("Caio", "Caia")

    resumed = reader_over(contents)
    resumed.open(checkpoint)

    assert_equal [{ "id" => "2", "name" => "Bia" }, { "id" => "3", "name" => "Caia" }], BatchDrain.call(resumed)
  end

  def test_a_changed_header_is_refused
    first = reader_over(+"id,name\n1,Ana\n2,Bia\n")
    first.open(nil)
    first.read

    assert_raises(Boto::Job::SourceChanged) do
      reader_over(+"name,id\n1,Ana\n2,Bia\n").open(first.checkpoint)
    end
  end

  def test_a_source_shorter_than_the_checkpoint_is_refused
    first = reader_over(+"id,name\n1,Ana\n2,Bia\n")
    first.open(nil)
    2.times { first.read }

    assert_raises(Boto::Job::SourceChanged) do
      reader_over(+"id,name\n1,Ana\n").open(first.checkpoint)
    end
  end

  def test_close_closes_the_source
    io = StringIO.new(+"a\n1\n")
    reader = Class.new(Boto::Job::CsvReader) do
      define_method(:source) { io }
    end.new({})
    reader.open(nil)

    reader.close

    assert_predicate io, :closed?
  end

  def test_a_project_must_write_the_source
    error = assert_raises(NotImplementedError) { Boto::Job::CsvReader.new({}).open(nil) }

    assert_includes error.message, "Boto::Job::CsvReader must implement source"
  end
end
