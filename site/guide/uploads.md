---
title: File uploads
parent: Guide
lang: en
permalink: /guide/uploads/
nav_order: 5
---

# File uploads

How an endpoint receives files: the `Boto::FormFile` field, the limits, the error responses and the tests.

A `Boto::FormFile` field in the `body` schema makes the endpoint receive
`multipart/form-data`:

```ruby
class Catalogo::ProductImageSchema < Boto::Schema
  field :image, Boto::FormFile, max: 5 * 1024 * 1024, types: %w[image/png image/jpeg]
  field :manuals, [Boto::FormFile], max: 3, types: %w[application/pdf], required: false
  field :alt, String, max: 120, required: false
end
```
{: data-file="apps/catalogo/src/schemas/product_image_schema.rb" }

```ruby
class Catalogo::Products::Images::Create < Boto::Endpoint
  post "/products/:id/images"
  param :id, Integer
  body Catalogo::ProductImageSchema

  def call(id:, body:)
    body.image.open { |io| ... }   # also filename, content_type, size, path and read
  end
end
```
{: data-file="apps/catalogo/src/endpoints/products/images/create.rb" }

| | |
|---|---|
| **File type** | Detected from the bytes (`marcel` gem), never from the name or the client's `Content-Type`. `types:` is required and accepts any MIME type and a wildcard (`image/*`). Text formats (CSV, JSON, TXT) use the extension and must really be text. |
| **Limits** | `max:`/`min:` in bytes per file; in a list, `max:` counts the files. The whole body has the limit of `app.uploads max_size:` (default 10 MiB), which cannot exceed the Rack multipart limit (10 GiB, `RACK_MULTIPART_PARSER_BYTESIZE_LIMIT`): the boot fails. Very large files should go straight to storage (a presigned URL). |
| **Responses** | 413 above the limit, 415 if the body is not multipart, 422 for a type, size or missing field error (`image`, `manuals[1]`). |
| **Temporary file** | Deleted when the request ends; to keep it, copy it before responding. The name (`filename`) already comes without directories or control bytes. |
| **OpenAPI** | The body comes out as `multipart/form-data`, and Swagger UI and Scalar show the file picker. |

Types that `marcel` does not know, and named sets, go in `config/app.rb`:

```ruby
Boto.configure do |app|
  app.uploads max_size: 20 * 1024 * 1024
  app.file_type "application/x-rh-export", signature: "RHX1", extensions: %w[rhx]
  app.file_type "application/x-legacy", check: ->(io) { io.read(4) == "LGC1" }
  app.file_types :gallery, app.env.fetch("GALLERY_TYPES", "image/png,image/jpeg").split(",")
end

field :photo, Boto::FormFile, types: :gallery
```

An unknown type in `types:` or in a set is an error at boot. In tests,
Rack itself builds the multipart:

```ruby
file = Rack::Multipart::UploadedFile.new("test/fixtures/foto.png", "image/png")
Rack::MockRequest.new(APP).post("/products/1/images", params: { image: file })
```
