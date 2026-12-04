---
title: Upload de arquivos
parent: Guia
lang: pt-BR
permalink: /guide/uploads/
nav_order: 5
---

# Upload de arquivos

Como um endpoint recebe arquivos: o campo `Boto::FormFile`, os limites, as respostas de erro e os testes.

Um campo `Boto::FormFile` no schema do `body` faz o endpoint receber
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
    body.image.open { |io| ... }   # também filename, content_type, size, path e read
  end
end
```
{: data-file="apps/catalogo/src/endpoints/products/images/create.rb" }

| | |
|---|---|
| **Tipo do arquivo** | Detectado pelos bytes (gem `marcel`), nunca pelo nome ou pelo `Content-Type` do cliente. `types:` é obrigatório e aceita qualquer tipo MIME e curinga (`image/*`). Formatos de texto (CSV, JSON, TXT) usam a extensão e precisam ser texto de verdade. |
| **Limites** | `max:`/`min:` em bytes por arquivo; numa lista, `max:` conta os arquivos. O corpo inteiro tem o limite de `app.uploads max_size:` (padrão 10 MiB), que não pode passar do limite de multipart do Rack (10 GiB, `RACK_MULTIPART_PARSER_BYTESIZE_LIMIT`): o boot falha. Arquivos muito grandes devem ir direto para o armazenamento (URL pré-assinada). |
| **Respostas** | 413 acima do limite, 415 se o corpo não for multipart, 422 por tipo, tamanho ou campo faltando (`image`, `manuals[1]`). |
| **Arquivo temporário** | Apagado ao fim do request; para guardar, copie antes de responder. O nome (`filename`) já vem sem diretórios nem bytes de controle. |
| **OpenAPI** | O corpo sai como `multipart/form-data`, e o Swagger UI e o Scalar mostram o seletor de arquivo. |

Tipos que o `marcel` não conhece e conjuntos nomeados ficam no `config/app.rb`:

```ruby
Boto.configure do |app|
  app.uploads max_size: 20 * 1024 * 1024
  app.file_type "application/x-rh-export", signature: "RHX1", extensions: %w[rhx]
  app.file_type "application/x-legacy", check: ->(io) { io.read(4) == "LGC1" }
  app.file_types :gallery, app.env.fetch("GALLERY_TYPES", "image/png,image/jpeg").split(",")
end

field :photo, Boto::FormFile, types: :gallery
```

Um tipo desconhecido em `types:` ou num conjunto é erro no boot. Nos testes,
o próprio Rack monta o multipart:

```ruby
file = Rack::Multipart::UploadedFile.new("test/fixtures/foto.png", "image/png")
Rack::MockRequest.new(APP).post("/products/1/images", params: { image: file })
```
