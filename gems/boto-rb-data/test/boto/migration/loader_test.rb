# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class LoaderTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir("boto-loader")
    @path = File.join(@tmp, "20261127120000_orders.rb")
  end

  def teardown
    FileUtils.remove_entry(@tmp)
  end

  def test_returns_the_definition_of_the_file_bound_to_the_ids
    File.write(@path, "Boto::Migration.define { create_table(:orders) { |t| t.string :name } }\n")

    definition = Boto::Migration::Loader.definition(@path, ids: :uuid_v4)

    assert_equal [:uuid_v4, "#{@path}:1"], [definition.ids, definition.location]
  end

  def test_a_file_without_define_is_refused
    File.write(@path, "1 + 1\n")

    error = assert_raises(ArgumentError) { Boto::Migration::Loader.definition(@path, ids: :integer) }

    assert_equal "20261127120000_orders.rb must return Boto::Migration.define { }", error.message
  end

  def test_loading_a_file_twice_gives_independent_definitions
    File.write(@path, "Boto::Migration.define { execute 'SELECT 1' }\n")

    first = Boto::Migration::Loader.definition(@path, ids: :integer)
    second = Boto::Migration::Loader.definition(@path, ids: :integer)

    refute_same first, second
    assert_equal first.location, second.location
  end
end
