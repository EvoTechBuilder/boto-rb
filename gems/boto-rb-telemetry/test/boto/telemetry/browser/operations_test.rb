# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class BrowserOperationsTest < Minitest::Test
  Operations = Boto::Telemetry::Browser::Operations

  def test_reads_the_names_into_a_set
    Dir.mktmpdir do |dir|
      path = File.join(dir, "operations.json")
      File.write(path, JSON.generate(["pedidos.ordersShow", "pedidos.ordersCreate"]))

      assert_equal Set["pedidos.ordersShow", "pedidos.ordersCreate"], Operations.read(path)
    end
  end

  def test_a_missing_file_means_no_operations
    assert_empty Operations.read(File.join(Dir.tmpdir, "boto-no-such-operations.json"))
    assert_empty Operations.read(nil)
  end

  def test_a_file_that_is_not_an_array_of_strings_fails_at_boot
    Dir.mktmpdir do |dir|
      path = File.join(dir, "operations.json")
      File.write(path, '{"pedidos.ordersShow": true}')

      error = assert_raises(ArgumentError) { Operations.read(path) }
      assert_includes error.message, "operations.json"
    end
  end

  def test_invalid_json_fails_at_boot
    Dir.mktmpdir do |dir|
      path = File.join(dir, "operations.json")
      File.write(path, "[not json")

      assert_raises(ArgumentError) { Operations.read(path) }
    end
  end
end
