---
title: File uploads
parent: Guide
lang: en
permalink: /guide/uploads/
nav_order: 5
---

# File uploads

How an endpoint receives files: the `Boto::FormFile` field, the limits, the error responses, the storage that keeps them and the tests.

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
| **Limits** | `max:`/`min:` in bytes per file; in a list, `max:` counts the files. The whole body has the limit of `app.uploads max_size:` (default 10 MiB), which cannot exceed the Rack multipart limit (10 GiB, `RACK_MULTIPART_PARSER_BYTESIZE_LIMIT`): the boot fails. |
| **Responses** | 413 above the limit, 415 if the body is not multipart, 422 for a type, size or missing field error (`image`, `manuals[1]`). |
| **Temporary file** | Deleted when the request ends. To keep the file, pass it to `storage.put` before responding (see [Storing files](#storing-files)). The name (`filename`) already comes without directories or control bytes. |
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

## Storing files

The `:storage` plugin keeps the files in services with a name, declared in
`config/storage.yml`. The file's presence turns the plugin on by itself; there
is no `plugin.use :storage` to write:

```yaml
# apps/catalogo/config/storage.yml
test:
  service: Disk
  root: tmp/storage

local:
  service: Disk
  root: storage

# boto credentials edit catalogo, with aws: { access_key_id:, secret_access_key: }
amazon:
  service: S3
  access_key_id: <%= credentials.dig(:aws, :access_key_id) %>
  secret_access_key: <%= credentials.dig(:aws, :secret_access_key) %>
  region: us-east-1
  bucket: catalogo-<%= env_name %>

# copies each file written to the primary into the mirrors; reads only from the primary
mirror:
  service: Mirror
  primary: local
  mirrors: [ amazon ]
```
{: data-file="apps/catalogo/config/storage.yml" }

Each environment picks the default service with `app.storage`:

```ruby
Boto.configure do |app|
  app.storage :local
end
```
{: data-file="apps/catalogo/config/app.rb" }

```ruby
Boto.configure do |app|
  app.storage :test
end
```
{: data-file="apps/catalogo/config/environments/test/app.rb" }

```ruby
Boto.configure do |app|
  app.storage :amazon
end
```
{: data-file="apps/catalogo/config/environments/production/app.rb" }

| Service | Options | Description |
|---|---|---|
| `Disk` | `root` (required), `prefix`, `url_expires_in`, `path` | Files in a folder, relative to the project or absolute. The project serves their URLs itself. |
| `Memory` | `prefix`, `url_expires_in` | Files in the process memory, for tests. The URLs are `memory://<key>`. |
| `S3` | `bucket`, `region` (required); `endpoint`, `access_key_id`, `secret_access_key`, `prefix`, `url_expires_in` | Amazon S3 or another compatible service (`endpoint:`). Without the keys, the SDK's default chain (IAM role, environment) is used. |
| `R2` | `bucket`, `account_id`, `access_key_id`, `secret_access_key` (required); `prefix`, `url_expires_in` | Cloudflare R2. Its region is always `auto`. |
| `Mirror` | `primary`, `mirrors` (required) | Writes to the primary and then to each mirror; reads and URLs come from the primary. Use it to move from one provider to another. |

The `S3` and `R2` services come from the `boto-rb-storage-s3` gem, which the
project's Gemfile must declare (`boto bundle` installs it). `path` is the prefix
where the project serves the signed URLs of the services that have no URL of their
own (default `/_boto/storage`). An unknown key, such as `root` in an `S3`, stops
the boot with the name of the service and the key.

In an endpoint or an operation, `storage` is the default service. `put` accepts
the `Boto::FormFile` of the body and returns a `Boto::Attachment`, which is the value that goes to the
database:

```ruby
class Catalogo::Products::Images::Create < Boto::Endpoint
  post "/products/:id/images"
  param :id, Integer
  body Catalogo::ProductImageSchema

  def call(id:, body:)
    attachment = storage.put(body.image, prefix: "products")
    { attachment: attachment.to_h, url: storage.url(attachment) }
  end
end
```
{: data-file="apps/catalogo/src/endpoints/products/images/create.rb" }

- **`storage.put(file, prefix:)`** names the key by the storage (the prefix and a
  UUID v7 with the extension of the detected type). The name the client sent is kept
  only as `filename`, never as a path.
- **`Boto::Attachment`** has `service`, `key`, `filename`, `content_type`, `size` and
  `checksum` (SHA-256). It is immutable and keeps the name of the service where the file is,
  so `open`, `delete` and `url` go to that service even after `app.storage` changes.
- **`storage.url(attachment, expires_in: 300, disposition: :attachment)`** gives a
  signed URL that expires. `disposition: :inline` shows the file in the browser instead of
  downloading it.
- **Other calls:** `storage.open(attachment) { |io| ... }` reads in streams,
  `storage.read(attachment)` returns the bytes, `storage.exist?(attachment)` and
  `storage.delete(attachment)` (deleting a file that does not exist is not an error).
- **Another service:** `storage(:amazon).put(body.image)` writes to a named
  service of `config/storage.yml`. A name that is not there raises
  `Boto::Storage::UnknownService`.
- **Keep the attachment in a model:** the attachment is a value of the model, saved in
  a `json` column:

```ruby
class Catalogo::Product < Boto::Model
  field :name, String
  field :image, Boto::Attachment, required: false
end
```
{: data-file="apps/catalogo/src/models/product.rb" }

`put` and `delete` refuse to run inside a `transaction` (`Boto::Storage::TransactionError`):
store the file before the transaction or after its commit. If the database write fails
after `put`, delete the file with `storage.delete(attachment)` so it is not left behind.

In tests, the `test` service of `config/storage.yml` writes to `tmp/storage`, which git
ignores. `Boto::Storage.for(:catalogo)` gives the default service of the booted project,
and `Boto::Storage.for(:catalogo, :amazon)` a named one:

```ruby
assert Boto::Storage.for(:catalogo).exist?(attachment)
```

To keep the tests away from the disk, change the `test` service to `service: Memory`
(its URLs are `memory://<key>`).
