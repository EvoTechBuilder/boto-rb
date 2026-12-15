# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tempfile"

class HandleTest < Minitest::Test
  PNG_BYTES = "\x89PNG\r\n\x1a\n#{'image body'.b}".b
  KEY_FORMAT = %r{\A[a-z0-9_-]+/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.png\z}
  PLAIN_KEY = "products/0193b1f2-7c1e-7a5b-9f0e-2a4c6e8d1f00.png"

  def setup
    @service = Boto::Storage::MemoryService.new(name: "local")
    @handle = Boto::Storage::Handle.new(@service)
  end

  def test_put_of_a_form_file_returns_an_attachment
    attachment = @handle.put(form_file, prefix: "products")

    assert_equal "local", attachment.service
    assert_match KEY_FORMAT, attachment.key
    assert_equal "foto.png", attachment.filename
    assert_equal "image/png", attachment.content_type
    assert_equal PNG_BYTES.bytesize, attachment.size
    assert_equal Boto::Storage::Checksum.of(StringIO.new(PNG_BYTES)), attachment.checksum
  end

  def test_put_of_an_io_detects_the_type_and_returns_an_attachment
    attachment = @handle.put(StringIO.new(PNG_BYTES), filename: "foto.png", content_type: "image/png")

    assert_equal "image/png", attachment.content_type
    assert_equal PNG_BYTES.bytesize, attachment.size
    assert_equal PNG_BYTES, @handle.read(attachment)
  end

  def test_put_joins_the_service_prefix_and_the_argument_prefix
    service = Boto::Storage::MemoryService.new(name: "local", prefix: "shop")
    attachment = Boto::Storage::Handle.new(service).put(form_file, prefix: "products")

    assert_match %r{\Ashop/products/}, attachment.key
  end

  def test_put_declared_type_different_from_detected_raises_type_mismatch
    error = assert_raises(Boto::Storage::TypeMismatch) do
      @handle.put(StringIO.new(PNG_BYTES), filename: "foto.jpg", content_type: "image/jpeg")
    end

    assert_includes error.message, "image/jpeg"
    assert_includes error.message, "image/png"
  end

  def test_put_of_an_io_without_metadata_raises
    assert_raises(ArgumentError) { @handle.put(StringIO.new(PNG_BYTES), filename: "foto.png") }
  end

  def test_open_with_block_yields_and_closes_the_io
    attachment = @handle.put(form_file)
    seen = nil

    @handle.open(attachment) { |io| seen = io }

    assert_predicate seen, :closed?
  end

  def test_open_without_block_returns_an_open_io
    attachment = @handle.put(form_file)

    assert_equal PNG_BYTES, @handle.open(attachment).read.b
  end

  def test_exist_and_delete
    attachment = @handle.put(form_file)

    assert @handle.exist?(attachment)
    assert_equal true, @handle.delete(attachment)
    refute @handle.exist?(attachment)
  end

  def test_delete_of_a_missing_file_returns_true
    assert_equal true, @handle.delete(attachment_for(PLAIN_KEY))
  end

  def test_tampered_key_raises_invalid_key
    attachment = attachment_for("../x")

    assert_raises(Boto::Storage::InvalidKey) { @handle.read(attachment) }
    assert_raises(Boto::Storage::InvalidKey) { @handle.exist?(attachment) }
    assert_raises(Boto::Storage::InvalidKey) { @handle.delete(attachment) }
    assert_raises(Boto::Storage::InvalidKey) { @handle.url(attachment) }
  end

  def test_attachment_of_another_service_goes_to_that_service
    other = Boto::Storage::MemoryService.new(name: "other")
    other_attachment = Boto::Storage::Handle.new(other).put(form_file)
    handle = Boto::Storage::Handle.new(@service, lookup: { "other" => other }.to_proc)

    assert_equal PNG_BYTES, handle.read(other_attachment)
    assert handle.exist?(other_attachment)
    assert_equal true, handle.delete(other_attachment)
    refute other.exist?(other_attachment.key)
  end

  def test_unknown_service_raises_unknown_service_with_its_name
    error = assert_raises(Boto::Storage::UnknownService) { @handle.read(attachment_for(PLAIN_KEY, service: "gone")) }

    assert_includes error.message, "gone"
  end

  def test_url_uses_the_service_signed_url
    attachment = @handle.put(form_file)

    assert_equal "memory://#{attachment.key}", @handle.url(attachment)
  end

  def test_url_rejects_an_unknown_disposition
    assert_raises(ArgumentError) { @handle.url(attachment_for(PLAIN_KEY), disposition: :download) }
  end

  def test_url_uses_the_url_signer_when_the_service_has_no_signed_url
    calls = []
    signer = lambda { |**options|
      calls << options
      "https://files.test/#{options[:key]}"
    }
    handle = Boto::Storage::Handle.new(plain_service(url_expires_in: 900), url_signer: signer)

    url = handle.url(attachment_for(PLAIN_KEY, service: "plain"), disposition: :inline)

    assert_equal "https://files.test/#{PLAIN_KEY}", url
    assert_equal "plain", calls.first[:service_name]
    assert_equal 900, calls.first[:expires_in]
    assert_equal :inline, calls.first[:disposition]
    assert_equal "foto.png", calls.first[:filename]
    assert_equal "image/png", calls.first[:content_type]
  end

  def test_url_without_signed_url_or_signer_raises_not_configured
    handle = Boto::Storage::Handle.new(plain_service)

    assert_raises(Boto::Storage::NotConfigured) { handle.url(attachment_for(PLAIN_KEY, service: "plain")) }
  end

  private

  def form_file
    tempfile = Tempfile.new(["foto", ".png"], binmode: true)
    tempfile.write(PNG_BYTES)
    tempfile.flush
    Boto::FormFile.new(filename: "foto.png", content_type: "image/png", size: PNG_BYTES.bytesize, tempfile:)
  end

  def attachment_for(key, service: "local")
    Boto::Attachment.new(service:, key:, filename: "foto.png", content_type: "image/png",
                         size: PNG_BYTES.bytesize, checksum: "sha256-test")
  end

  def plain_service(**)
    Boto::Storage::Service.new(name: "plain", **)
  end
end
