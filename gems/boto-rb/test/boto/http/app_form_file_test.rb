# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "json"
require "stringio"

module FormFileShop
  class ImageSchema < Boto::Schema
    field :image, Boto::FormFile, max: 1024, types: %w[image/png]
    field :photos, [Boto::FormFile], max: 3, types: %w[image/*], required: false
    field :alt, String, required: false
  end

  class GallerySchema < Boto::Schema
    field :photos, [Boto::FormFile], types: %w[image/*]
  end

  class NoteSchema < Boto::Schema
    field :text, String
  end

  class Upload < Boto::Endpoint
    post "/images"
    body ImageSchema

    def call(body:) = { name: body.image.filename, type: body.image.content_type }
  end

  class Gallery < Boto::Endpoint
    post "/gallery"
    body GallerySchema

    def call(body:) = { names: body.photos.map(&:filename) }
  end

  class Probe < Boto::Endpoint
    post "/probe"
    body ImageSchema

    def call(body:) = { path: body.image.path }
  end

  # The error detail carries the tempfile path, so the test can check the file is gone after a failure.
  class Crash < Boto::Endpoint
    post "/crash"
    body ImageSchema

    def call(body:) = raise(Boto::Error::BadRequest.new(body.image.path))
  end

  class Note < Boto::Endpoint
    post "/notes"
    body NoteSchema

    def call(body:) = { text: body.text }
  end
end

module FormFileSmall
  class Schema < Boto::Schema
    field :image, Boto::FormFile, max: 16, types: %w[image/png]
  end

  class Upload < Boto::Endpoint
    post "/images"
    body Schema

    def call(body:) = { ok: true }
  end
end

module FormFileSets
  class Schema < Boto::Schema
    field :image, Boto::FormFile, types: :images
  end

  class Upload < Boto::Endpoint
    post "/images"
    body Schema

    def call(body:) = { ok: true }
  end
end

module FormFileBadSet
  class Schema < Boto::Schema
    field :image, Boto::FormFile, types: :missing
  end

  class Upload < Boto::Endpoint
    post "/images"
    body Schema

    def call(body:) = { ok: true }
  end
end

module Boto
  class AppFormFileTest < Minitest::Test
    BOUNDARY = "AaB03x"
    FORM_TYPE = "multipart/form-data; boundary=#{BOUNDARY}"
    JSON_TYPE = "application/json"
    FIXTURES = File.expand_path("../../fixtures/form_file", __dir__)

    def app_for(namespace = FormFileShop, **options)
      App.new(namespace: namespace, env_name: "test", error_output: StringIO.new, **options)
    end

    def post_form(app, parts, path = "/images")
      Rack::MockRequest.new(app).post(path, input: raw_multipart(parts), "CONTENT_TYPE" => FORM_TYPE)
    end

    def post_json(app, path, body)
      Rack::MockRequest.new(app).post(path, input: body, "CONTENT_TYPE" => JSON_TYPE)
    end

    def png = { name: "image", file: "sample.png", type: "image/png" }

    def raw_multipart(parts)
      "#{parts.map { |part| part_bytes(part) }.join}--#{BOUNDARY}--\r\n"
    end

    def part_bytes(part)
      header = "--#{BOUNDARY}\r\nContent-Disposition: form-data; name=\"#{part[:name]}\""
      return "#{header}\r\n\r\n#{part[:text]}\r\n" if part.key?(:text)

      "#{header}; filename=\"#{part[:file]}\"\r\nContent-Type: #{part[:type]}\r\n\r\n" \
        "#{File.binread(File.join(FIXTURES, part[:file]))}\r\n"
    end

    def json_of(response) = JSON.parse(response.body)

    def test_valid_upload_returns_name_and_sniffed_type
      response = post_form(app_for, [png])

      assert_equal 200, response.status
      assert_equal({ "name" => "sample.png", "type" => "image/png" }, json_of(response))
    end

    def test_list_of_files_is_received_in_order
      parts = [{ name: "photos[]", file: "sample.png", type: "image/png" },
               { name: "photos[]", file: "sample.jpg", type: "image/jpeg" }]
      response = post_form(app_for, parts, "/gallery")

      assert_equal 200, response.status
      assert_equal({ "names" => %w[sample.png sample.jpg] }, json_of(response))
    end

    def test_wrong_type_is_unprocessable_on_its_field
      response = post_form(app_for, [{ name: "image", file: "sample.pdf", type: "image/png" }])

      assert_equal 422, response.status
      assert_equal [{ "param" => "image", "message" => "must be one of: image/png" }], json_of(response)["errors"]
    end

    def test_wrong_type_in_list_names_the_item_index
      parts = [{ name: "photos[]", file: "sample.png", type: "image/png" },
               { name: "photos[]", file: "sample.pdf", type: "application/pdf" }]
      response = post_form(app_for, parts, "/gallery")

      assert_equal 422, response.status
      assert_equal "photos[1]", json_of(response)["errors"].first["param"]
    end

    def test_file_above_max_size_is_unprocessable
      response = post_form(app_for(FormFileSmall), [png], "/images")

      assert_equal 422, response.status
      assert_equal "image", json_of(response)["errors"].first["param"]
    end

    def test_missing_required_file_is_unprocessable
      response = post_form(app_for, [{ name: "alt", text: "oi" }])

      assert_equal 422, response.status
      assert_equal "image", json_of(response)["errors"].first["param"]
    end

    def test_json_body_on_multipart_endpoint_is_unsupported_media_type
      response = post_json(app_for, "/images", '{"image":"x"}')

      assert_equal 415, response.status
    end

    def test_body_above_upload_max_size_is_payload_too_large
      response = post_form(app_for(upload_max_size: 100), [png])

      assert_equal 413, response.status
    end

    def test_types_set_is_resolved_with_the_registry
      registry = FormFile::TypeRegistry.new(sets: { images: %w[image/png image/jpeg] })
      app = app_for(FormFileSets, file_types: registry)

      assert_equal 200, post_form(app, [png]).status

      response = post_form(app, [{ name: "image", file: "sample.pdf", type: "application/pdf" }])
      assert_equal 422, response.status
    end

    def test_unknown_types_set_is_a_boot_error
      error = assert_raises(App::BootError) { app_for(FormFileBadSet) }

      assert_includes error.message, "unknown file type set :missing"
    end

    def test_tempfile_is_removed_after_the_request
      response = post_form(app_for, [png], "/probe")
      path = json_of(response)["path"]

      assert_equal 200, response.status
      refute File.exist?(path)
    end

    def test_tempfile_is_removed_after_an_endpoint_error
      response = post_form(app_for, [png], "/crash")
      path = json_of(response)["detail"]

      assert_equal 400, response.status
      refute File.exist?(path)
    end

    def test_json_endpoint_still_works_on_the_same_app
      app = app_for
      response = post_json(app, "/notes", '{"text":"oi"}')

      assert_equal 200, response.status
      assert_equal({ "text" => "oi" }, json_of(response))
      assert_equal 200, post_form(app, [png]).status
    end
  end
end
