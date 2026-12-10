# frozen_string_literal: true

require "test_helper"

class Scheduling::Partners::KeyTest < Minitest::Test
  def test_generated_keys_are_long_and_different
    refute_equal Scheduling::Partners::Key.generate, Scheduling::Partners::Key.generate
    assert_operator Scheduling::Partners::Key.generate.length, :>=, 40
  end

  def test_digest_is_sha256_in_hex_and_never_the_key
    digest = Scheduling::Partners::Key.digest("some-key")

    assert_match(/\A\h{64}\z/, digest)
    refute_equal "some-key", digest
  end

  def test_the_same_key_has_the_same_digest
    assert_equal Scheduling::Partners::Key.digest("k"), Scheduling::Partners::Key.digest("k")
  end
end
