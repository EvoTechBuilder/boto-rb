# frozen_string_literal: true

require "test_helper"

class Boto::AppRequestInputTest < Minitest::Test
  RequestInput = Boto::App::RequestInput

  def test_query_hash_reads_the_query_string
    assert_equal({ "a" => "1", "b" => "x" }, RequestInput.query_hash({ "QUERY_STRING" => "a=1&b=x" }))
  end

  def test_query_hash_is_empty_without_a_query_string
    assert_equal({}, RequestInput.query_hash({}))
  end

  def test_body_error_without_path_is_named_body
    errors = RequestInput.body_errors([{ path: "", message: "is required" }])

    assert_equal [{ param: "body", message: "is required" }], errors
  end

  def test_body_error_keeps_the_field_path
    errors = RequestInput.body_errors([{ path: "name", message: "must be a string" }])

    assert_equal [{ param: "name", message: "must be a string" }], errors
  end

  def test_indexed_files_names_each_file_of_a_list
    assert_equal [["photos[0]", :first], ["photos[1]", :second]], RequestInput.indexed_files("photos", %i[first second])
  end

  def test_file_type_error_is_nil_without_a_file
    assert_nil RequestInput.file_type_error("avatar", ["image/png"], nil)
  end
end
