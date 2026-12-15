---
title: Upload de arquivos
parent: Guia
lang: pt-BR
permalink: /guide/uploads/
nav_order: 5
---

# Upload de arquivos

Como um endpoint recebe arquivos: o campo `Boto::FormFile`, os limites, as respostas de erro, o armazenamento que guarda os arquivos e os testes.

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
| **Limites** | `max:`/`min:` em bytes por arquivo; numa lista, `max:` conta os arquivos. O corpo inteiro tem o limite de `app.uploads max_size:` (padrão 10 MiB), que não pode passar do limite de multipart do Rack (10 GiB, `RACK_MULTIPART_PARSER_BYTESIZE_LIMIT`): o boot falha. |
| **Respostas** | 413 acima do limite, 415 se o corpo não for multipart, 422 por tipo, tamanho ou campo faltando (`image`, `manuals[1]`). |
| **Arquivo temporário** | Apagado ao fim do request. Para guardar o arquivo, passe-o ao `storage.put` antes de responder (veja [Guardar arquivos](#guardar-arquivos)). O nome (`filename`) já vem sem diretórios nem bytes de controle. |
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

## Guardar arquivos

O plugin `:storage` guarda os arquivos em serviços com nome, declarados em
`config/storage.yml`. A presença do arquivo liga o plugin sozinha; não há
`plugin.use :storage` para escrever:

```yaml
# apps/catalogo/config/storage.yml
test:
  service: Disk
  root: tmp/storage

local:
  service: Disk
  root: storage

# boto credentials edit catalogo, com aws: { access_key_id:, secret_access_key: }
amazon:
  service: S3
  access_key_id: <%= credentials.dig(:aws, :access_key_id) %>
  secret_access_key: <%= credentials.dig(:aws, :secret_access_key) %>
  region: us-east-1
  bucket: catalogo-<%= env_name %>

# copia cada arquivo gravado no primary para os mirrors; lê só do primary
mirror:
  service: Mirror
  primary: local
  mirrors: [ amazon ]
```
{: data-file="apps/catalogo/config/storage.yml" }

Cada ambiente escolhe o serviço padrão com `app.storage`:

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

| Serviço | Opções | Descrição |
|---|---|---|
| `Disk` | `root` (obrigatória), `prefix`, `url_expires_in`, `path` | Arquivos numa pasta, relativa ao projeto ou absoluta. O projeto serve as URLs dele. |
| `Memory` | `prefix`, `url_expires_in` | Arquivos na memória do processo, para testes. As URLs são `memory://<key>`. |
| `S3` | `bucket`, `region` (obrigatórias); `endpoint`, `access_key_id`, `secret_access_key`, `prefix`, `url_expires_in` | Amazon S3 ou outro serviço compatível (`endpoint:`). Sem as chaves, vale a cadeia padrão do SDK (role do IAM, ambiente). |
| `R2` | `bucket`, `account_id`, `access_key_id`, `secret_access_key` (obrigatórias); `prefix`, `url_expires_in` | Cloudflare R2. A região é sempre `auto`. |
| `Mirror` | `primary`, `mirrors` (obrigatórias) | Grava no primary e depois em cada mirror; leituras e URLs vêm do primary. Serve para trocar de provedor. |

Os serviços `S3` e `R2` vêm da gem `boto-rb-storage-s3`, que o Gemfile do
projeto precisa declarar (o `boto bundle` a instala). `path` é o prefixo onde o
projeto serve as URLs assinadas dos serviços que não têm URL própria (padrão
`/_boto/storage`). Uma chave desconhecida, como `root` num `S3`, para o boot
com o nome do serviço e da chave.

No endpoint e na operation, `storage` é o serviço padrão. `put` aceita o
`Boto::FormFile` do body e devolve um `Boto::Attachment`, que é o valor que vai
para o banco:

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

- **`storage.put(arquivo, prefix:)`** nomeia a chave pelo storage (o prefixo e um
  UUID v7 com a extensão do tipo detectado). O nome que o cliente mandou fica só
  em `filename`, nunca como caminho.
- **`Boto::Attachment`** tem `service`, `key`, `filename`, `content_type`, `size` e
  `checksum` (SHA-256). É imutável e guarda o nome do serviço onde o arquivo está,
  então `open`, `delete` e `url` vão para esse serviço mesmo depois de o `app.storage` mudar.
- **`storage.url(anexo, expires_in: 300, disposition: :attachment)`** devolve uma URL
  assinada e temporária. `disposition: :inline` mostra o arquivo no navegador em vez de baixá-lo.
- **Outras chamadas:** `storage.open(anexo) { |io| ... }` lê em streaming,
  `storage.read(anexo)` devolve os bytes, `storage.exist?(anexo)` e
  `storage.delete(anexo)` (apagar um arquivo que não existe não é erro).
- **Outro serviço:** `storage(:amazon).put(body.image)` grava num serviço nomeado
  do `config/storage.yml`. Um nome que não está lá levanta
  `Boto::Storage::UnknownService`.
- **Guarde o anexo num model:** o anexo é um valor do model, gravado numa coluna
  `json`:

```ruby
class Catalogo::Product < Boto::Model
  field :name, String
  field :image, Boto::Attachment, required: false
end
```
{: data-file="apps/catalogo/src/models/product.rb" }

`put` e `delete` recusam rodar dentro de `transaction` (`Boto::Storage::TransactionError`):
guarde o arquivo antes da transação ou depois do commit. Se a gravação no banco
falhar depois do `put`, apague o arquivo com `storage.delete(anexo)` para ele não
ficar para trás.

Nos testes, o serviço `test` do `config/storage.yml` grava em `tmp/storage`, que o
git ignora. `Boto::Storage.for(:catalogo)` devolve o serviço padrão do projeto
carregado, e `Boto::Storage.for(:catalogo, :amazon)` um serviço nomeado:

```ruby
assert Boto::Storage.for(:catalogo).exist?(attachment)
```

Para não usar disco nos testes, troque o serviço `test` por `service: Memory`
(as URLs dele são `memory://<key>`).
