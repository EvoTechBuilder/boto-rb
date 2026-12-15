# frozen_string_literal: true

require "test_helper"

module Boto
  module Storage
    class KeyTest < Minitest::Test
      UUID = "0190c0a0-0000-7000-8000-000000000000"
      UUID_PATTERN = /\h{8}-\h{4}-7\h{3}-[89ab]\h{3}-\h{12}/

      def test_generates_prefixed_key_with_uuid_v7_and_extension
        key = Key.generate(prefix: "avatars/users", content_type: "image/png")

        assert_match %r{\Aavatars/users/#{UUID_PATTERN}\.png\z}o, key
      end

      def test_generates_key_without_prefix
        key = Key.generate(prefix: nil, content_type: "image/png")

        assert_match(/\A#{UUID_PATTERN}\.png\z/o, key)
      end

      def test_uuid_is_version_7
        key = Key.generate(prefix: nil, content_type: "image/png")
        uuid = key.delete_suffix(".png")

        assert_equal "7", uuid.delete("-")[12]
      end

      def test_extension_comes_from_the_content_type
        assert_equal ".jpg", File.extname(Key.generate(prefix: nil, content_type: "image/jpeg"))
        assert_equal ".txt", File.extname(Key.generate(prefix: nil, content_type: "text/plain"))
      end

      def test_unknown_content_type_has_no_extension
        key = Key.generate(prefix: nil, content_type: "application/x-unknown-zzz")

        refute_includes key, "."
      end

      def test_extension_is_not_taken_from_a_file_name
        assert_raises(ArgumentError) do
          Key.generate(prefix: nil, content_type: "image/png", name: "shell.exe")
        end
      end

      def test_refuses_invalid_prefixes
        invalid = ["", ".", "..", "a/../b", "a/./b", "/a", "a/", "a//b", "a\\b", "A/b", "a\u0000b", "a\nb"]

        invalid.each do |prefix|
          assert_raises(InvalidKey, "prefix #{prefix.inspect}") do
            Key.generate(prefix: prefix, content_type: "image/png")
          end
        end
      end

      def test_validate_accepts_generated_keys
        key = Key.generate(prefix: "avatars", content_type: "image/png")

        assert_equal key, Key.validate!(key)
      end

      def test_validate_accepts_key_without_prefix_or_extension
        assert_equal UUID, Key.validate!(UUID)
      end

      def test_validate_refuses_unsafe_keys
        invalid = [
          "../x", "/a/b.png", "a\\b", "A/b.png", "a//b.png", "a/b.png\n",
          "#{UUID}.PNG", "a/#{UUID}.png\n", "a//#{UUID}.png", "A/#{UUID}.png",
          "a\\#{UUID}.png", "../#{UUID}.png", "/a/#{UUID}.png", "a/./#{UUID}.png"
        ]

        invalid.each do |key|
          assert_raises(InvalidKey, "key #{key.inspect}") { Key.validate!(key) }
        end
      end

      def test_validate_refuses_non_string
        assert_raises(InvalidKey) { Key.validate!(nil) }
      end
    end
  end
end
