# frozen_string_literal: true

require "test_helper"

class Boto::Security::PasswordTest < Minitest::Test
  FAST_COST = { n: 2**10, r: 8, p: 1 }.freeze
  PASSWORD = "correct horse"

  def test_verify_accepts_the_right_password_and_rejects_the_wrong_one
    hash = Boto::Security::Password.hash(PASSWORD, cost: FAST_COST)

    assert Boto::Security::Password.verify(PASSWORD, hash)
    refute Boto::Security::Password.verify("battery staple", hash)
  end

  def test_same_password_gives_different_hashes
    first = Boto::Security::Password.hash(PASSWORD, cost: FAST_COST)
    second = Boto::Security::Password.hash(PASSWORD, cost: FAST_COST)

    refute_equal first, second
  end

  def test_hash_format_carries_scheme_and_costs
    hash = Boto::Security::Password.hash(PASSWORD, cost: FAST_COST)

    assert hash.start_with?("$scrypt$v1$1024$8$1$")
    assert_equal 8, hash.split("$").length
  end

  def test_default_cost_is_n_32768_r_8_p_1
    hash = Boto::Security::Password.hash(PASSWORD)

    assert hash.start_with?("$scrypt$v1$32768$8$1$")
    assert Boto::Security::Password.verify(PASSWORD, hash)
  end

  def test_hash_rejects_empty_or_non_string_password
    assert_raises(ArgumentError) { Boto::Security::Password.hash(nil, cost: FAST_COST) }
    assert_raises(ArgumentError) { Boto::Security::Password.hash("", cost: FAST_COST) }
    assert_raises(ArgumentError) { Boto::Security::Password.hash(123, cost: FAST_COST) }
  end

  def test_verify_is_false_for_non_string_password
    hash = Boto::Security::Password.hash(PASSWORD, cost: FAST_COST)

    refute Boto::Security::Password.verify(nil, hash)
    refute Boto::Security::Password.verify(123, hash)
  end

  def test_verify_is_false_for_malformed_hashes
    refute Boto::Security::Password.verify(PASSWORD, nil)
    refute Boto::Security::Password.verify(PASSWORD, 42)
    refute Boto::Security::Password.verify(PASSWORD, "")
    refute Boto::Security::Password.verify(PASSWORD, "lixo")
  end

  def test_verify_is_false_for_unknown_version
    hash = Boto::Security::Password.hash(PASSWORD, cost: FAST_COST)

    refute Boto::Security::Password.verify(PASSWORD, hash.sub("$v1$", "$v9$"))
  end

  def test_verify_is_false_for_broken_base64
    hash = Boto::Security::Password.hash(PASSWORD, cost: FAST_COST)
    salt, key = hash.split("$").last(2)

    refute Boto::Security::Password.verify(PASSWORD, forge(1024, 8, 1, "#{salt}x", key))
    refute Boto::Security::Password.verify(PASSWORD, forge(1024, 8, 1, salt, "!!!!"))
  end

  def test_verify_is_false_for_absurd_costs_without_computing_them
    salt = "c2FsdHNhbHRzYWx0c2FsdA=="
    key = "a2V5a2V5a2V5a2V5a2V5a2V5a2V5a2V5a2V5a2V5a2U="

    refute Boto::Security::Password.verify(PASSWORD, forge(2**21, 8, 1, salt, key))
    refute Boto::Security::Password.verify(PASSWORD, forge(3, 8, 1, salt, key))
    refute Boto::Security::Password.verify(PASSWORD, forge(1024, 0, 1, salt, key))
    refute Boto::Security::Password.verify(PASSWORD, forge(1024, 33, 1, salt, key))
    refute Boto::Security::Password.verify(PASSWORD, forge(1024, 8, 17, salt, key))
    # In range one by one, but 128 * N * r would be 4 GiB.
    refute Boto::Security::Password.verify(PASSWORD, forge(2**20, 32, 1, salt, key))
  end

  def test_verify_accepts_a_hash_with_n_2_17_and_r_8
    cost = { n: 2**17, r: 8, p: 1 }
    hash = Boto::Security::Password.hash(PASSWORD, cost: cost)

    assert hash.start_with?("$scrypt$v1$131072$8$1$")
    assert Boto::Security::Password.verify(PASSWORD, hash)
  end

  def test_module_without_arguments_keeps_object_hash
    assert_kind_of Integer, Boto::Security::Password.hash
    assert({ Boto::Security::Password => true }[Boto::Security::Password])
  end

  private

  def forge(n, r, p, salt, key)
    "$scrypt$v1$#{n}$#{r}$#{p}$#{salt}$#{key}"
  end
end
