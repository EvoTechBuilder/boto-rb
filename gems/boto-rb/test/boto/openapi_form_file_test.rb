# frozen_string_literal: true

require "test_helper"
require "stringio"

module OpenAPIFormFileShop
  class ImageSchema < Boto::Schema
    field :image, Boto::FormFile, types: %w[image/png]
    field :photos, [Boto::FormFile], types: %w[image/*], required: false
    field :alt, String, required: false
  end

  class GallerySchema < Boto::Schema
    field :photos, [Boto::FormFile], types: :gallery
  end

  class NoteSchema < Boto::Schema
    field :text, String
  end

  class Upload < Boto::Endpoint
    post "/images"
    body ImageSchema

    def call(body:) = { ok: true }
  end

  class Gallery < Boto::Endpoint
    post "/gallery"
    body GallerySchema

    def call(body:) = { ok: true }
  end

  class CreateNote < Boto::Endpoint
    post "/notes"
    body NoteSchema

    def call(body:) = { ok: true }
  end
end

class OpenAPIFormFileTest < Minitest::Test
  REGISTRY = Boto::FormFile::TypeRegistry.new(sets: { gallery: %w[image/png image/jpeg] })
  MULTIPART = "multipart/form-data"
  JSON = "application/json"

  def test_file_endpoint_describes_its_body_as_multipart
    body = operation("/images", "post")["requestBody"]

    assert_equal true, body["required"]
    assert_equal [MULTIPART], body["content"].keys
    assert_equal "#/components/schemas/ImageSchema", body["content"][MULTIPART]["schema"]["$ref"]
  end

  def test_encoding_carries_the_accepted_types_of_each_file_field
    encoding = operation("/images", "post")["requestBody"]["content"][MULTIPART]["encoding"]

    assert_equal({ "image" => { "contentType" => "image/png" }, "photos" => { "contentType" => "image/*" } }, encoding)
  end

  def test_schema_component_describes_files_as_binary
    properties = document.dig("components", "schemas", "ImageSchema", "properties")

    assert_equal({ "type" => "string", "format" => "binary" }, properties["image"])
    assert_equal({ "type" => "array", "items" => { "type" => "string", "format" => "binary" } }, properties["photos"])
  end

  def test_types_set_is_resolved_in_the_encoding
    encoding = operation("/gallery", "post")["requestBody"]["content"][MULTIPART]["encoding"]

    assert_equal({ "photos" => { "contentType" => "image/png, image/jpeg" } }, encoding)
  end

  def test_file_endpoint_answers_415
    assert_includes operation("/images", "post")["responses"].keys, "415"
  end

  def test_json_endpoint_does_not_answer_415
    refute_includes operation("/notes", "post")["responses"].keys, "415"
  end

  def test_json_endpoint_keeps_json_body_without_encoding
    content = operation("/notes", "post")["requestBody"]["content"]

    assert_equal [JSON], content.keys
    assert_equal({ "$ref" => "#/components/schemas/NoteSchema" }, content[JSON]["schema"])
    refute content[JSON].key?("encoding")
  end

  private

  def operation(path, verb)
    document.dig("paths", path, verb)
  end

  def document
    @document ||= begin
      app = Boto::App.new(namespace: OpenAPIFormFileShop, env_name: "test", error_output: StringIO.new,
                          file_types: REGISTRY)
      Boto::OpenAPI.generate(app, title: "docs", version: "development")
    end
  end
end
