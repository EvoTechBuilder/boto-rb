# frozen_string_literal: true

require "test_helper"
require "tempfile"

module Boto
  module Types
    class FileTest < Minitest::Test
      def form_file(size: 10, filename: "a.png")
        tempfile = Tempfile.new("upload")
        Boto::FormFile.new(filename:, content_type: "image/png", size:, tempfile:)
      end

      def file_type(**options)
        Types.build(Boto::FormFile, types: %w[image/png], **options)
      end

      def errors_for(type, value)
        error = assert_raises(Types::Invalid) { type.coerce(value) }
        error.errors.map { |item| [item[:path], item[:message]] }
      end

      def test_build_accepts_a_list_of_types_and_freezes_it
        type = file_type
        assert_instance_of File, type
        assert_equal %w[image/png], type.types
        assert_predicate type.types, :frozen?
        assert_predicate type.types.first, :frozen?
      end

      def test_build_accepts_a_symbol_for_a_named_set
        assert_equal :gallery, Types.build(Boto::FormFile, types: :gallery).types
      end

      def test_build_copies_the_caller_list_without_freezing_its_strings
        list = ["image/png".dup]
        type = Types.build(Boto::FormFile, types: list)
        refute_same list, type.types
        refute_predicate list.first, :frozen?
      end

      def test_build_requires_types
        error = assert_raises(ArgumentError) { Types.build(Boto::FormFile) }
        assert_equal "Boto::FormFile fields need types:", error.message
      end

      def test_build_rejects_invalid_types
        [[], [1], "image/png", ""].each do |invalid|
          error = assert_raises(ArgumentError) { Types.build(Boto::FormFile, types: invalid) }
          assert_equal "types: must be a Symbol or a non-empty list of Strings", error.message
        end
      end

      def test_build_rejects_enum_and_pattern
        assert_raises(ArgumentError) { file_type(enum: %w[a]) }
        assert_raises(ArgumentError) { file_type(pattern: /\Aa\z/) }
      end

      def test_build_rejects_invalid_bounds
        assert_raises(ArgumentError) { file_type(min: -1) }
        assert_raises(ArgumentError) { file_type(max: 1.5) }
        assert_raises(ArgumentError) { file_type(min: 5, max: 2) }
      end

      def test_types_is_only_for_files
        error = assert_raises(ArgumentError) { Types.build(String, types: %w[image/png]) }
        assert_equal "types: is only supported for Boto::FormFile", error.message
        assert_raises(ArgumentError) { Types.build([String], types: %w[image/png]) }
      end

      def test_coerce_returns_the_same_file
        file = form_file
        assert_same file, file_type.coerce(file)
      end

      def test_coerce_refuses_non_files
        assert_equal [["", "must be a file"]], errors_for(file_type, "a.png")
        assert_equal [["", "must be a file"]], errors_for(file_type, { filename: "a.png" })
      end

      def test_coerce_checks_min_size
        type = file_type(min: 20)
        assert_equal [["", "must have at least 20 bytes"]], errors_for(type, form_file(size: 10))
        file = form_file(size: 20)
        assert_same file, type.coerce(file)
      end

      def test_coerce_checks_max_size
        assert_equal [["", "must have at most 5 bytes"]], errors_for(file_type(max: 5), form_file(size: 6))
      end

      def test_dump_returns_the_filename
        assert_equal "a.png", file_type.dump(form_file(filename: "a.png"))
      end

      def test_json_schema_is_a_binary_string
        type = file_type
        assert_equal({ "type" => "string", "format" => "binary" }, type.json_schema)
        assert_predicate type.json_schema, :frozen?
      end
    end
  end
end
