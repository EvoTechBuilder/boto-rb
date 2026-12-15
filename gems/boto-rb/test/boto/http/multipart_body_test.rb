# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "rack/multipart"
require "tempfile"

module Boto
  class MultipartBodyTest < Minitest::Test
    FIXTURES = File.expand_path("../../fixtures/form_file", __dir__)
    FORM_TYPE = "multipart/form-data; boundary=AaB03x"
    JSON_TYPE = "application/json"
    MAX_SIZE = 1024
    NO_TYPES = [].freeze

    def fixture(name) = File.join(FIXTURES, name)

    def upload(name, type = "image/png", filename: nil)
      Rack::Multipart::UploadedFile.new(fixture(name), type, filename: filename)
    end

    def multipart_env(params)
      Rack::MockRequest.env_for("/", method: "POST", params: params)
    end

    def json_env(body)
      Rack::MockRequest.env_for("/", method: "POST", input: body, "CONTENT_TYPE" => JSON_TYPE)
    end

    def parse(env, max_size: MAX_SIZE, extra_types: NO_TYPES)
      MultipartBody.parse(env, max_size: max_size, extra_types: extra_types)
    end

    def test_non_multipart_body_raises_unsupported_media_type
      assert_raises(Boto::Error::UnsupportedMediaType) { parse(json_env('{"a":1}')) }
    end

    def test_declared_length_above_max_raises_payload_too_large_before_reading
      env = multipart_env("image" => upload("sample.png"))
      env["CONTENT_LENGTH"] = "2000000"
      assert_raises(Boto::Error::PayloadTooLarge) { parse(env, max_size: 4) }
    end

    def test_body_above_max_without_content_length_raises_payload_too_large
      env = multipart_env("file" => upload("sample.png"))
      env.delete("CONTENT_LENGTH")
      assert_raises(Boto::Error::PayloadTooLarge) { parse(env, max_size: 10) }
    end

    def test_malformed_multipart_raises_bad_request
      env = Rack::MockRequest.env_for("/", method: "POST", input: "x",
                                           "CONTENT_TYPE" => "multipart/form-data; boundary=")
      assert_raises(Boto::Error::BadRequest) { parse(env) }
    end

    def test_file_gets_type_sniffed_from_bytes
      files, tempfiles = parse(multipart_env("image" => upload("sample.png")))
      file = files["image"]

      assert_instance_of Boto::FormFile, file
      assert_equal "image/png", file.content_type
      assert_equal "sample.png", file.filename
      assert_equal File.size(fixture("sample.png")), file.size
      assert_equal 1, tempfiles.size
    ensure
      MultipartBody.cleanup(tempfiles) if tempfiles
    end

    def test_zip_sent_as_png_is_sniffed_as_zip
      files, tempfiles = parse(multipart_env("image" => upload("sample.zip", "image/png", filename: "foto.png")))

      assert_equal "application/zip", files["image"].content_type
      assert_equal "foto.png", files["image"].filename
    ensure
      MultipartBody.cleanup(tempfiles) if tempfiles
    end

    def test_arrays_of_files_are_converted_item_by_item
      body = raw_multipart([["photos[]", "sample.png", "image/png"], ["photos[]", "sample.pdf", "application/pdf"]])
      files, tempfiles = parse(Rack::MockRequest.env_for("/", method: "POST", input: body, "CONTENT_TYPE" => FORM_TYPE))

      assert_equal %w[image/png application/pdf], files["photos"].map(&:content_type)
      assert_equal 2, tempfiles.size
    ensure
      MultipartBody.cleanup(tempfiles) if tempfiles
    end

    def test_extra_type_with_extension_mismatch_has_nil_type
      extra = FormFile::ExtraType.new(mime: "application/x-test", signature: "TESTDATA", extensions: %w[tst])
      files, tempfiles = parse(multipart_env("doc" => upload_bytes("TESTDATA", "doc.txt")), extra_types: [extra])

      assert_nil files["doc"].content_type
    ensure
      MultipartBody.cleanup(tempfiles) if tempfiles
    end

    def test_extra_type_with_matching_extension_keeps_its_mime
      extra = FormFile::ExtraType.new(mime: "application/x-test", signature: "TESTDATA", extensions: %w[tst])
      files, tempfiles = parse(multipart_env("doc" => upload_bytes("TESTDATA", "DOC.TST")), extra_types: [extra])

      assert_equal "application/x-test", files["doc"].content_type
    ensure
      MultipartBody.cleanup(tempfiles) if tempfiles
    end

    def test_cleanup_closes_and_removes_tempfiles
      _files, tempfiles = parse(multipart_env("image" => upload("sample.png")))
      paths = tempfiles.map(&:path)

      MultipartBody.cleanup(tempfiles)

      assert(tempfiles.all?(&:closed?))
      refute(paths.any? { |path| File.exist?(path) })
    end

    def test_cleanup_ignores_tempfiles_already_closed
      _files, tempfiles = parse(multipart_env("image" => upload("sample.png")))
      MultipartBody.cleanup(tempfiles)

      MultipartBody.cleanup(tempfiles)
      assert(tempfiles.all?(&:closed?))
    end

    private

    # Builds the body by hand: Rack's test generator cannot encode repeated `name[]` parts.
    def raw_multipart(parts)
      body = parts.map do |name, filename, type|
        bytes = File.binread(fixture(filename))
        "--AaB03x\r\nContent-Disposition: form-data; name=\"#{name}\"; filename=\"#{filename}\"\r\n" \
          "Content-Type: #{type}\r\n\r\n#{bytes}\r\n"
      end
      "#{body.join}--AaB03x--\r\n"
    end

    def upload_bytes(bytes, filename)
      file = Tempfile.new(["upload", File.extname(filename)])
      file.binmode.write(bytes)
      file.close
      Rack::Multipart::UploadedFile.new(file.path, "application/octet-stream", filename: filename)
    end
  end
end
