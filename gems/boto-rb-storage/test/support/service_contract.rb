# frozen_string_literal: true

require "stringio"

# Behaviour every Service must have. Including classes define build_service.
module ServiceContract
  KEY = "contract/0193b1f2-7c1e-7a5b-9f0e-2a4c6e8d1f00.txt"
  OTHER_KEY = "contract/0193b1f2-7c1e-7a5b-9f0e-2a4c6e8d1f01.txt"
  BODY = "hello storage"

  def test_write_then_open_returns_the_bytes
    service = build_service
    write(service, KEY, BODY)

    assert_equal BODY.b, service.open(KEY).read.b
  end

  def test_write_then_exist
    service = build_service
    refute service.exist?(KEY)

    write(service, KEY, BODY)

    assert service.exist?(KEY)
    refute service.exist?(OTHER_KEY)
  end

  def test_delete_removes_the_key
    service = build_service
    write(service, KEY, BODY)

    assert_equal true, service.delete(KEY)
    refute service.exist?(KEY)
  end

  def test_delete_of_a_missing_key_returns_true
    assert_equal true, build_service.delete(OTHER_KEY)
  end

  def test_open_of_a_missing_key_raises
    assert_raises(Boto::Storage::NotFound) { build_service.open(OTHER_KEY) }
  end

  private

  def write(service, key, body)
    service.write(key, StringIO.new(body), content_type: "text/plain", checksum: "sha256-test")
  end
end
