# frozen_string_literal: true

require "test_helper"
require_relative "../../support/service_contract"

class MirrorServiceTest < Minitest::Test
  BODY = "hello storage"
  NOTE = { filename: "note.txt", content_type: "text/plain" }.freeze

  class FailingService < Boto::Storage::MemoryService
    def write(*, **) = raise(IOError, "mirror is down")
  end

  class PlainService < Boto::Storage::MemoryService
    undef_method :signed_url
  end

  def setup
    @primary = Boto::Storage::MemoryService.new(name: "local")
    @mirror = Boto::Storage::MemoryService.new(name: "amazon")
    @service = build_mirror(primary: @primary, mirrors: [@mirror])
    @handle = Boto::Storage::Handle.new(@service)
  end

  def test_put_writes_the_same_key_to_primary_and_mirror
    attachment = put_note(@handle)

    assert @primary.exist?(attachment.key)
    assert_equal BODY.b, @mirror.open(attachment.key).read.b
  end

  def test_attachment_records_the_primary_name
    assert_equal "local", put_note(@handle).service
  end

  def test_put_uses_the_primary_prefix
    primary = Boto::Storage::MemoryService.new(name: "local", prefix: "docs")
    handle = Boto::Storage::Handle.new(build_mirror(primary:, mirrors: [@mirror]))

    assert_match %r{\Adocs/}, put_note(handle).key
  end

  def test_open_read_and_exist_look_only_at_the_primary
    attachment = put_note(@handle)
    @mirror.write(attachment.key, StringIO.new("other bytes"), content_type: "text/plain", checksum: "x")

    assert_equal BODY.b, @handle.read(attachment)
    assert @handle.exist?(attachment)
  end

  def test_exist_is_false_when_only_the_mirror_still_has_the_file
    attachment = put_note(@handle)
    @primary.delete(attachment.key)

    refute @handle.exist?(attachment)
    assert @mirror.exist?(attachment.key)
  end

  def test_delete_removes_from_primary_and_mirror
    attachment = put_note(@handle)

    assert @handle.delete(attachment)

    refute @primary.exist?(attachment.key)
    refute @mirror.exist?(attachment.key)
  end

  def test_failing_mirror_raises_and_leaves_the_primary_empty
    service = build_mirror(primary: @primary, mirrors: [FailingService.new(name: "amazon")])

    assert_raises(IOError) { service.write(ServiceContract::KEY, StringIO.new(BODY), content_type: "text/plain", checksum: "x") }
    refute @primary.exist?(ServiceContract::KEY)
  end

  def test_url_uses_the_primary_signed_url
    attachment = put_note(@handle)

    assert_equal "memory://#{attachment.key}", @handle.url(attachment)
    assert @service.respond_to?(:signed_url)
  end

  def test_respond_to_signed_url_is_false_when_the_primary_has_none
    service = build_mirror(primary: PlainService.new(name: "local"), mirrors: [@mirror])

    refute service.respond_to?(:signed_url)
  end

  def test_refuses_prefix_on_the_mirror
    assert_raises(ArgumentError) { build_mirror(primary: @primary, mirrors: [@mirror], prefix: "docs") }
  end

  def test_refuses_an_empty_mirror_list
    assert_raises(ArgumentError) { build_mirror(primary: @primary, mirrors: []) }
  end

  def test_refuses_a_mirror_inside_a_mirror
    nested = build_mirror(primary: @mirror, mirrors: [Boto::Storage::MemoryService.new(name: "other")])

    assert_raises(ArgumentError) { build_mirror(primary: @primary, mirrors: [nested]) }
    assert_raises(ArgumentError) { build_mirror(primary: nested, mirrors: [@mirror]) }
  end

  def test_refuses_a_primary_that_is_not_a_service
    assert_raises(ArgumentError) { build_mirror(primary: "local", mirrors: [@mirror]) }
  end

  private

  def build_mirror(primary:, mirrors:, **options)
    Boto::Storage::MirrorService.new(name: "backup", primary:, mirrors:, **options)
  end

  def put_note(handle)
    handle.put(StringIO.new(BODY), **NOTE)
  end
end
