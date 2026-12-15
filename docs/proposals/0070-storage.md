# 0070: armazenamento de arquivos (`boto-rb-storage` e `boto-rb-storage-s3`)

Status: implementada

## Problema

O upload já existe no core: um campo `Boto::FormFile` no `body` faz o
endpoint aceitar `multipart/form-data`, confere o tipo nos bytes e limita o
tamanho. Mas o arquivo vive num tempfile que é apagado no fim do request
(`site/guide/uploads.md`: "to keep it, copy it before responding"). Hoje cada
projeto escreve à mão onde guardar, como nomear, como referenciar no banco,
como gerar o link e como apagar, e é aí que aparecem os erros clássicos:
nome do cliente usado como caminho, `..` no caminho, link público e eterno,
arquivo servido como HTML no domínio do app, chamada bloqueante ao S3.

O `CLAUDE.md` já reserva o nome: "Armazenamento fica para uma futura
`boto-rb-storage`".

## API pública

### Configuração: `config/storage.yml` e `app.storage`

O `config/storage.yml` declara
**serviços com nome**, e cada ambiente escolhe qual usar. A presença do
arquivo liga o plugin `:storage` sozinho (`Boto::AutoPlugins`, como o
`:database` com o `database.yml`); não há `plugin.use :storage` a escrever.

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

cloudflare:
  service: R2
  account_id: <%= env.fetch("R2_ACCOUNT_ID") %>
  access_key_id: <%= credentials.dig(:r2, :access_key_id) %>
  secret_access_key: <%= credentials.dig(:r2, :secret_access_key) %>
  bucket: catalogo-<%= env_name %>

# copia cada arquivo gravado no primary para os mirrors; lê só do primary
mirror:
  service: Mirror
  primary: local
  mirrors: [ amazon ]
```

```ruby
# apps/catalogo/config/app.rb
Boto.configure do |app|
  app.storage :local
end

# apps/catalogo/config/environments/test/app.rb
Boto.configure do |app|
  app.storage :test
end

# apps/catalogo/config/environments/production/app.rb
Boto.configure do |app|
  app.storage :amazon
end
```

- **Nomes:** as chaves de topo são nomes livres (`[a-z][a-z0-9_]*`), não
  ambientes. `app.storage :nome` escolhe o serviço padrão do ambiente (o
  `app.storage` é do core, como o `app.web`: guarda o nome, e a
  `boto-rb-storage` o confere no boot); o arquivo de ambiente troca o do
  `config/app.rb`. Sem
  `app.storage` com um `storage.yml` presente, ou com um nome que não está
  no arquivo, o boot para com os nomes disponíveis.
- **ERB:** como no `database.yml`, com `env` (o env do projeto),
  `credentials` (as do projeto) e `env_name` (o ambiente atual). Caminhos relativos partem da pasta do
  projeto. Só os serviços que o
  ambiente usa precisam das variáveis e das credentials: o padrão, os que o
  `Mirror` dele cita e os pedidos com `service:` no código. Faltou uma
  delas: o boot para com o arquivo, o serviço e a chave. O `amazon` sem
  credentials não quebra o boot de development.
- **Serviços que vêm prontos:** `Disk` e `Mirror` na `boto-rb-storage`; `S3`
  e `R2` na `boto-rb-storage-s3`. `Memory` (Hash do processo, para testes
  sem disco) também na base. Outros, por gem (veja "Outros serviços").
- O YAML é lido com `YAML.safe_load`, sem aliases nem classes; chave
  desconhecida para o serviço (`root` num `S3`) para o boot com o serviço e
  a chave: um erro de digitação não vira um padrão silencioso.

| Chave | Serviços | Padrão | |
|---|---|---|---|
| `service` | todos | obrigatória | `Disk`, `Memory`, `Mirror`, `S3`, `R2` ou o nome que outra gem registra |
| `root` | `Disk` | obrigatória | pasta, relativa à do projeto ou absoluta |
| `path` | serviços servidos pelo app (`Disk`, `Memory`, os sem URL própria) | `/_boto/storage` | onde o plugin serve as URLs assinadas pelo Boto |
| `bucket` | `S3`, `R2` | obrigatória | |
| `region` | `S3` | obrigatória | no `R2` é sempre `auto` |
| `account_id` | `R2` | obrigatória | monta o endpoint `https://<account_id>.r2.cloudflarestorage.com` |
| `endpoint` | `S3` | sem | URL de outro serviço compatível com S3 (MinIO, Spaces, B2) |
| `access_key_id`, `secret_access_key` | `S3`, `R2` | sem | no `S3`, sem elas vale a cadeia padrão do SDK (IAM role, env); no `R2` são obrigatórias |
| `primary`, `mirrors` | `Mirror` | obrigatórias | nomes de outros serviços do arquivo (sem `Mirror` dentro de `Mirror`) |
| `prefix` | todos menos `Mirror` | sem | prefixo de todas as chaves (um bucket para vários projetos) |
| `url_expires_in` | todos menos `Mirror` | `300` | segundos de validade padrão das URLs |

**`Mirror`:** o `put` grava no `primary` e depois em cada mirror, em
paralelo (`concurrently`); `open`, `exist?` e `url` só olham o `primary`;
`delete` apaga em todos. Serve para migrar de provedor: espelha, copia os
antigos, troca o `app.storage` para o novo. A cópia dos antigos fica fora
desta proposta (veja "Fora de escopo").

### No endpoint e na operation

```ruby
class Catalogo::Products::Images::Create < Boto::Endpoint
  post "/products/:id/images"
  param :id, Integer
  body Catalogo::ProductImageSchema   # field :image, Boto::FormFile, types: %w[image/png image/jpeg]
  returns Catalogo::ProductSchema

  def call(id:, body:)
    attachment = storage.put(body.image, prefix: "products")
    Catalogo::Products::AttachImage.call(id:, image: attachment).value!
  rescue StandardError
    storage.delete(attachment) if attachment   # nada de arquivo órfão quando o banco falha
    raise
  end
end
```

```ruby
class Catalogo::Products::Show < Boto::Endpoint
  get "/products/:id"
  param :id, Integer
  returns Catalogo::ProductSchema   # field :image_url, String, required: false
  repository :product_repository

  def call(id:)
    product = product_repository.find(id) or not_found
    { **product.to_h, image_url: product.image && storage.url(product.image) }
  end
end
```

Assinaturas (`Boto::Storage::Helpers`, privadas, incluídas em
`Boto::Endpoint`, `Boto::Operation` e `Boto::Middleware` quando a gem é
carregada, como o `publish` do `:pubsub`):

```ruby
storage                                    # => o serviço padrão (app.storage); NotConfigured sem storage.yml

storage.put(form_file, prefix: nil)        # => Boto::Attachment, no serviço padrão do ambiente
storage(:amazon).put(form_file)            # num serviço nomeado do storage.yml
storage.put(io, filename:, content_type:, prefix: nil)  # IO qualquer (gerado pelo app); confere o tipo nos bytes do mesmo jeito
storage.open(attachment) { |io| ... }      # leitura em streaming; sem bloco, devolve o IO (quem chama fecha)
storage.read(attachment)                   # => String binária (para arquivo pequeno)
storage.exist?(attachment)                 # => true/false
storage.delete(attachment)                 # => true; apagar o que não existe não é erro
storage.url(attachment, expires_in: 300, disposition: :attachment)  # => String assinada e temporária
```

`disposition:` é `:attachment` (padrão, o navegador baixa) ou `:inline`.

### O anexo: `Boto::Attachment`

O `put` devolve um valor imutável, sem IO, que é o que vai para o banco.
Ele guarda o nome do serviço: `open`,
`delete` e `url` de um anexo vão sempre ao serviço onde ele está, mesmo que
o `app.storage` do ambiente tenha mudado. Anexo de um serviço que não está
mais no `storage.yml` levanta `Boto::Storage::UnknownService` com o nome.

```ruby
Boto::Attachment = Data.define(:service, :key, :filename, :content_type, :size, :checksum)
# service:      "local" (o nome do storage.yml onde foi gravado; num Mirror, o primary)
# key:          "products/0193b1f2-7c1e-7a5b-9f0e-2a4c6e8d1f00.png" (gerada pelo storage)
# filename:     "foto da loja.png" (o FormFile já saneado; só metadado, nunca caminho)
# content_type: "image/png" (o detectado nos bytes)
# size:         48213
# checksum:     "sha256-Vt6b...=" (SHA-256 em base64, conferido pelo S3 no upload)
```

### No model e no repository (`boto-rb-data`)

```ruby
class Catalogo::Product < Boto::Model
  field :name, String
  field :image, Boto::Attachment, required: false
end
```

```ruby
Boto::Migration.define do
  create_table :products do
    primary_key :id
    column :name, :string
    column :image, :json, null: true
  end
end
```

A coluna é `json` (o mesmo mapeamento do `Boto::Json`): o repository grava
`attachment.to_h` e devolve um `Boto::Attachment` na leitura. Sem tabela de
blobs nem polimorfismo: o anexo é um valor do model, como um decimal. Vários
arquivos por registro ficam numa tabela própria (`product_images` com
`belongs_to`), que já é o padrão do Boto para "muitos".

### Testes

```ruby
class Catalogo::Products::Images::CreateTest < Minitest::Test
  def test_stores_the_image
    file = Rack::Multipart::UploadedFile.new("test/fixtures/foto.png", "image/png")
    response = Rack::MockRequest.new(APP).post("/products/1/images", params: { image: file })

    assert_equal 201, response.status
    attachment = Catalogo::ProductRepository.find(1).image
    assert Boto::Storage.for(:catalogo).exist?(attachment)   # o serviço test do storage.yml (Disk em tmp/storage)
  end
end
```

O serviço `test` grava em `tmp/storage` (ignorado pelo git) e
nenhum teste precisa de rede. Quem não quer disco nos testes usa `service:
Memory`: guarda num Hash do processo, apaga tudo com `clear` e gera URLs
`memory://<key>`.

### Outros serviços

Um serviço é uma classe que herda de `Boto::Storage::Service`, declara as
chaves que aceita no `storage.yml` e implementa quatro métodos com IO:
`write(key, io, content_type:, checksum:)`, `open(key)` (um IO lido em
blocos; quem chama fecha), `exist?(key)` e `delete(key)`. O resto (chave,
tipo, checksum, `Attachment`, URL) fica na classe base. A gem registra o
nome ao ser carregada:

```ruby
# lib/boto/storage/gcs.rb de uma gem boto-storage-gcs
class Acme::GcsService < Boto::Storage::Service
  options required: %i[bucket project_id], optional: %i[credentials_json]
  # write, open, exist?, delete e, se o provedor assina URLs, signed_url
end

Boto::Storage::Service.register("GCS", Acme::GcsService)
```

**URL: do provedor ou do app.** O quinto método, `signed_url(key,
expires_in:, disposition:, filename:, content_type:)`, é opcional. Quem tem
URL pré-assinada no provedor (`S3`, `R2`, GCS) o implementa, e o arquivo
sai direto do provedor. Quem não tem não escreve nada: a base gera a URL
assinada pelo Boto (`<path>/<serviço>/<key>?…`, HMAC) e o plugin serve o
arquivo pelo `open` do serviço, com os mesmos headers de segurança. É o
caminho do `Disk` e do `Memory`, e serve para um serviço de terceiro que
guarde os bytes num lugar sem URL própria (o banco, um SFTP): a parte
sensível (assinatura, expiração, `nosniff`, CSP, disposition) nunca é
reescrita pela gem.

E o projeto usa `service: GCS` num serviço do `storage.yml`. A
`boto-rb-storage-s3` registra `S3` e `R2` do mesmo jeito; nome registrado duas vezes para o boot.
Como os kits de UI, o serviço só vale no projeto cujo grupo
`boto_project_<nome>` do Bundler declara a gem.

### CLI

- **`boto generate`:** o tipo `attachment` em `model` e `migration`
  (`boto g model catalogo product name:string image:attachment`) gera
  `field :image, Boto::Attachment` e a coluna `:json`; em `schema`, o tipo
  `file{tipos}` gera o campo de upload
  (`"image:file{image/png,image/jpeg}"` vira `field :image, Boto::FormFile,
  types: %w[image/png image/jpeg]`), com as chaves entre aspas como no
  `decimal{p,s}`.
- **`boto check`** (lê os serviços do `storage.yml` com o mesmo leitor, sem
  exigir as variáveis e as credentials):
  - falha com um `service` que nenhuma gem do projeto registra (`S3` sem a
    `boto-rb-storage-s3` no Gemfile do projeto), com o nome da gem;
  - falha com `app.storage` de um nome que não está no arquivo (em qualquer
    ambiente de `config/environments/`), com `Mirror` que cita nome
    inexistente ou outro `Mirror`;
  - falha com `storage.yml` numa library ou num spa;
  - avisa sobre model com campo `Boto::Attachment` num projeto sem
    `storage.yml` (a library que define o model fica de fora: vale o
    projeto que a referencia e guarda os dados);
  - avisa sobre `production` usando um `Disk` (vários contêineres não veem
    o mesmo disco) ou um `Memory`;
  - avisa sobre o `root` de um `Disk` dentro da solution sem estar no
    `.gitignore`.
- **`boto new`:** o `.gitignore` da solution ganha `apps/*/storage/` e
  `apps/*/tmp/` (o `/tmp/` de hoje só ignora a pasta da raiz, e o
  `tmp/storage` do serviço `test` de um webapi iria para o git), e o
  `.dockerignore` ganha `**/storage/` e `**/tmp/`. Solutions antigas
  recebem o aviso do `boto check` sobre o `root` fora do `.gitignore`.
- **`boto deploy prepare`:** copia o `config/storage.yml` (é config, como o
  `database.yml`) e nunca a pasta do `root` do `disk` (como já não copia
  `*.key`). Em produção, o `disk` só serve com um volume montado num `root`
  absoluto; a página de deploy do site explica e recomenda o `s3` ou o `r2`.
- **`boto run`:** nada novo; o `disk` serve as próprias URLs.
- **`boto add`** não cria `storage.yml`: o arquivo nasce à mão ou pelo
  `boto g storage <projeto> [s3|r2]`, que escreve o `storage.yml` do
  exemplo acima (`test` e `local` em `Disk`, o serviço de nuvem pedido e o
  `Mirror` comentados), o `app.storage :local` no
  `config/app.rb`, o `app.storage :test` no ambiente `test` e, com `s3` ou
  `r2`, o `app.storage` do `production` e a `boto-rb-storage-s3` no Gemfile
  do projeto, com a nota de rodar `boto bundle`.

## Estrutura

Duas gems novas.

**`gems/boto-rb-storage/`**, a base (depende de `boto-rb` e
`boto-rb-security`, pelo `Boto::Security::SecretKey`; sem SDK de nuvem):

```
lib/boto/storage.rb                    # Boto::Storage.for(:projeto), erros
lib/boto/storage/version.rb
lib/boto/storage/config_file.rb        # lê o config/storage.yml (serviços nomeados, chaves de cada um)
lib/boto/storage/registry.rb           # os serviços do projeto, montados uma vez no boot, por nome
lib/boto/storage/mirror_service.rb
lib/boto/storage/attachment_check.rb   # valida o service do anexo contra o registro
lib/boto/storage/helpers.rb            # storage nos endpoints, operations e middlewares
lib/boto/storage/service.rb            # base: put, open, read, exist?, delete, url; register e options
lib/boto/storage/key.rb                # gera e valida chaves (prefixo, UUID v7, extensão do tipo)
lib/boto/storage/checksum.rb           # SHA-256 em streaming (OpenSSL::Digest)
lib/boto/storage/disk_service.rb       # escreve em .tmp + rename; caminho preso ao root
lib/boto/storage/memory_service.rb
lib/boto/storage/signed_url.rb         # HMAC das URLs servidas pelo app (subchave :storage da BOTO_SECRET_KEY)
lib/boto/storage/file_server.rb        # GET <path>/<serviço>/<key>?…: confere a assinatura e serve pelo open do serviço
lib/boto/plugins/storage.rb            # Boto::Plugins::Storage (scope :global), start, health_checks
lib/boto/auto_plugins/storage.rb       # liga o :storage quando existe config/storage.yml
```

**`gems/boto-rb-storage-s3/`** (depende de `boto-rb-storage` e de
`aws-sdk-s3`, declarado no gemspec):

```
lib/boto/storage/s3.rb                 # registra S3 e R2
lib/boto/storage/s3/version.rb
lib/boto/storage/s3/service.rb         # Boto::Storage::S3::Service: put_object, get_object, presigner
lib/boto/storage/s3/r2_service.rb      # herda do S3: endpoint pelo account_id, region "auto", chaves obrigatórias
```

O R2 não ganha gem própria: a API é a do S3 e só mudam o endpoint e a
região. Uma gem separada repetiria o cliente inteiro e dividiria cada
correção em dois lugares. MinIO, Spaces e B2 usam `service: S3` com
`endpoint`.

O ERB com `env` e `credentials` adiados (a falta só falha no bloco que é
usado, com o caminho do arquivo) hoje vive em `Boto::Database::ConfigFile`,
no `boto-rb-data`. A parte genérica (renderizar e conferir os marcadores de
um bloco) sobe para o core como `Boto::YamlConfig`, com o `DeferredEnv` e o
`DeferredCredentials`, e ganha o `env_name`; o `database.yml` (que escolhe o
bloco pelo ambiente) e o `storage.yml` (que escolhe pelos nomes usados)
passam a usá-la, sem a `boto-rb-storage` depender do `boto-rb-data`. Refatoração interna: as
mensagens e o comportamento do `database.yml` não mudam.

No core (`boto-rb`), pequeno e sem IO:

- `lib/boto/attachment.rb`: o `Data.define` com `to_h`/`from_h` e a
  validação dos campos;
- `Boto::Configuration#storage`: `app.storage :nome` guarda o nome, como o
  `app.web` guarda as opções; quem valida é a `boto-rb-storage`, no boot;
- `Boto::Model::Strictness`: `Boto::Attachment` como tipo aceito ("must be a
  Boto::Attachment");
- `Boto::Schema` recusa `Boto::Attachment` como campo (a resposta leva a URL,
  não o anexo; veja "Alternativas").

Em `boto-rb-data`: `Repository::Mapping::ColumnTypes` mapeia
`Boto::Attachment => %i[json]`, e o `ModelMapper`/`TypeConversion`
serializam e reconstroem como fazem com o `Boto::Json`.

Em `boto-rb-cli`: o tipo `attachment` e o `file{…}` no `FieldSpec`, o
gerador `storage`, os avisos em `warnings/storage/` do `boto check`, o
`.gitignore`/`.dockerignore` da solution e a exclusão no `deploy prepare`.

## Fase do roadmap

Entra na 3.0.0, junto com a `boto-rb-orm` (proposta 0071). Nada do storage
quebra código existente; ele vai na 3.0 porque a `main` já é a 3.0.

## Performance

- **Boot:** o `storage.yml` é lido e validado uma vez, e só os serviços que
  o ambiente usa são montados; o plugin resolve o `root` (e cria a pasta), deriva a subchave
  HMAC uma vez e, no `s3`/`r2`, monta o `Aws::S3::Client` no `start` de cada
  worker (nunca antes do fork, como as conexões do banco).
- **Por request sem storage:** o plugin é global só para casar o `path` das
  URLs servidas pelo app (uma comparação de prefixo); quando todos os
  serviços do ambiente têm `signed_url` (só `S3`/`R2`), ele não entra na
  pilha. O helper `storage` é uma leitura do `ProjectContext`.
- **`put`:** uma passada no tempfile para o SHA-256 e a cópia em blocos de
  64 KiB (`IO.copy_stream`), sem carregar o arquivo na memória.
- **Async:**
  - `S3`: o `aws-sdk-s3` usa `Net::HTTP`, cujos sockets cedem a vez ao
    reactor com o fiber scheduler (o `:telemetry` já mede esses spans
    `http`). Vários arquivos em paralelo com `concurrently`.
  - `Disk`: no Linux com o seletor io_uring do `io-event`, a leitura e a
    escrita de arquivo cedem a vez; nos outros seletores (kqueue, epoll),
    escrita em arquivo comum não é assíncrona no SO e bloqueia o tempo de
    copiar o bloco. O tamanho já é limitado pelo `app.uploads max_size:`
    (10 MiB), e o aviso de reactor bloqueado do `boto run` aponta quando
    pesa. Por isso o `Disk` é a peça de desenvolvimento e de servidor
    único; produção com vários processos usa o `S3`.
  - Servir arquivo pelo app: se o IO do `open` responde a `path` (o
    `Disk`), o corpo responde a `to_path` (`Rack::Files`, com Range) e o
    Falcon manda o arquivo sem ler tudo; se não, o corpo lê o IO em blocos
    de 64 KiB e cada bloco cede a vez ao reactor (sem Range). A memória
    gasta depende do `open` do serviço: um que devolve o arquivo inteiro num
    `StringIO` gasta o arquivo inteiro.
- **`transaction`:** `put` e `delete` recusam rodar dentro de `transaction`
  (como o `publish`): IO lento segura a conexão do banco e um rollback deixa
  o arquivo órfão. O `Repository.test_transaction` é aceito, como no
  `publish`.

## Segurança

- **Tipo:** o `put` de um `FormFile` usa o `content_type` já detectado nos
  bytes pelo core; o `put` de um IO detecta de novo com o `marcel` e recusa
  (`Boto::Storage::TypeMismatch`) quando o declarado não bate. O cliente
  nunca escolhe o tipo gravado.
- **Chave e caminho:** a chave é sempre gerada (`<prefix>/<UUID v7>.<ext do
  tipo>`); o nome do cliente é só metadado. `prefix:` aceita
  `[a-z0-9_-]` separados por `/`, sem `.`/`..` e sem `/` no começo; o resto
  levanta no `put`. Toda chave lida (`open`, `delete`, `url`, rota do
  `Disk`) passa pelo mesmo validador, e o `Disk` ainda confere que o
  caminho expandido fica dentro do `root` (defesa dupla contra um anexo
  adulterado no banco).
- **URLs:** sempre temporárias (`url_expires_in:` padrão 300 s; não existe
  URL pública eterna nesta proposta). No `S3`, URL pré-assinada SigV4 do
  próprio SDK. Nos serviços servidos pelo app (`Disk`, `Memory` e os sem
  `signed_url`), HMAC-SHA256 com a subchave HKDF `:storage` da
  `BOTO_SECRET_KEY` (credentials ou env, como `:sessions` e o snapshot do
  web) sobre serviço, chave, expiração, disposition, nome e tipo; comparação com
  `Rack::Utils.secure_compare`; sem `BOTO_SECRET_KEY` fora de development o
  boot para. Expirada ou adulterada: 404 (não revela se o arquivo existe).
- **Servir sem virar XSS:** a resposta servida pelo app leva o `content-type`
  gravado, `x-content-type-options: nosniff`, `content-security-policy:
  default-src 'none'; sandbox` e `content-disposition` com o nome em
  `filename*=UTF-8''…`. `disposition: :inline` só vale para tipos que o
  navegador não executa (imagens rasterizadas, PDF, áudio, vídeo, texto
  simples); SVG e HTML saem sempre como `attachment`. No `S3`, os mesmos
  `response-content-type` e `response-content-disposition` vão assinados.
- **Integridade:** o SHA-256 vai no `put` do S3 (`checksum_sha256`), que
  recusa bytes corrompidos no caminho.
- **Segredos:** chaves do S3 e do R2 pelo `credentials` do ERB do
  `storage.yml` (ou, no S3, pela cadeia do SDK), nunca escritas no arquivo,
  que vai para o git; o `boto check` avisa sobre `access_key_id` ou
  `secret_access_key` literais no `storage.yml`; o `:telemetry` passa a
  mascarar `X-Amz-Signature` e `X-Amz-Credential` na query (entram no filtro
  padrão; hoje não são mascarados).
- **Sem autorização embutida:** quem chama `storage.url` decide quem pode ver
  (o endpoint já tem `:auth` e `authorize`). A URL é um capability token de
  vida curta.

## Compatibilidade

Só adições, na 3.0.0 (a quebra da 3.0 é a da proposta 0071, não esta). Gem nova, `Boto::Attachment` novo no core, tipo
novo no `boto-rb-data`, tipos novos no `boto generate`, avisos novos no
`boto check`. O `.gitignore`/`.dockerignore` só mudam em solutions novas.
Projetos que já copiam o tempfile por conta própria seguem iguais.

CHANGELOG (`Unreleased` → `Added`): as gems `boto-rb-storage` (o plugin
`:storage` ligado pelo `config/storage.yml`, `disk`, `memory`, registro de
serviços de terceiros) e `boto-rb-storage-s3` (`s3` e `r2`); o gerador
`boto g storage`;
`Boto::Attachment` em models e no `boto-rb-data`; os tipos `attachment` e
`file{…}` do `boto generate`; os avisos do `boto check`.

Site, nas duas línguas: `guide/uploads.md` ganha a seção "Storing files"
(e perde o "copy it before responding"), `reference/plugins.md` ganha
`:storage`, `guide/database.md` ganha o `Boto::Attachment`,
`guide/deploy.md` explica volume x S3, e `guide/generators.md` e a
referência do `boto generate` listam os tipos novos. O tutorial não muda.

## Testes planejados

- **`Key`:** gera `prefix/uuid.ext`; recusa `..`, `/` inicial, `\`, bytes de
  controle e prefixo fora do padrão; extensão vem do tipo, nunca do nome.
- **`DiskService`:** `put`/`open`/`read`/`exist?`/`delete` numa pasta
  temporária; escrita atômica (falha no meio não deixa arquivo); caminho
  fora do `root` recusado mesmo com chave adulterada.
- **`MemoryService`:** o mesmo contrato (um teste de contrato compartilhado
  roda nos três serviços).
- **`S3::Service` e `R2Service`:** com o
  `Aws::S3::Client.new(stub_responses: true)` do SDK, sem rede: parâmetros
  do `put_object` (checksum, content type), URL pré-assinada com
  `response-content-disposition`; o R2 monta o endpoint pelo `account_id`,
  usa `auto` e recusa `region` e `endpoint`; conferir que o checksum que o
  SDK manda é aceito pelo R2 (se não for, o `R2Service` o desliga).
- **`ConfigFile` e `app.storage`:** escolhe o serviço do ambiente (o do
  arquivo de ambiente vence o do `config/app.rb`); nome ausente, sem
  `app.storage`, chave desconhecida, `service` não registrado e `Mirror`
  inválido param o boot com o caminho; credentials e variáveis de um
  serviço não usado não são exigidas; `env_name` no ERB.
- **`MirrorService`:** grava no primary e nos mirrors, lê do primary, apaga
  em todos; falha num mirror levanta depois de gravar no primary (o anexo
  devolvido não existe, então o `put` apaga do primary antes de levantar).
- **Anexo com `service`:** `open`/`url`/`delete` vão ao serviço gravado no
  anexo, não ao padrão; serviço removido do arquivo levanta
  `UnknownService`.
- **`Boto::YamlConfig`:** a suíte atual do `database.yml` passa sem
  mudança depois da extração.
- **`SignedUrl` e `FileServer`:** URL válida serve 200 com os headers de
  segurança; expirada, adulterada (cada campo, o serviço incluído) ou de
  outro projeto: 404; SVG pedido `:inline` sai `attachment`; Range funciona
  no `Disk`; `SCRIPT_NAME` do gateway no caminho; um serviço de teste sem
  `signed_url`, com `open` que devolve um IO sem `path`, recebe URL do app e
  é servido em blocos; um com `signed_url` nunca passa pelo `FileServer`.
- **Plugin:** ligado só com `config/storage.yml`; `start` cria o cliente;
  health check `storage` (root gravável, `head_bucket`); fora da pilha no
  `s3`/`r2`/`memory`.
- **Helpers:** `storage` sem plugin levanta `NotConfigured` com o nome do
  projeto; `put`/`delete` dentro de `transaction` levantam, dentro de
  `test_transaction` passam; `put` de IO com tipo errado levanta.
- **Core e data:** `Boto::Attachment` aceito no model e recusado no schema;
  ida e volta pelo repository em SQLite.
- **CLI:** geradores com `attachment`, `file{…}` e `storage`; cada aviso do
  `boto check` com e sem o problema; `deploy prepare` com o `storage.yml` e
  sem a pasta do `root`.
- **Exemplo:** o `examples/store` ganha imagem de produto com o `local` (`Disk`) em
  development e o `test` (`Disk` em `tmp/storage`) nos testes, coberto pelo smoke da CI.

## Fora de escopo

- Upload direto do navegador ao S3 (URL pré-assinada de `PUT`/POST policy):
  pede um fluxo de confirmação (o servidor conferir o tipo depois); próxima
  proposta, sobre esta base.
- Variantes e transformação de imagem (miniaturas): dependência nativa
  pesada (libvips); fica para uma gem própria.
- Copiar os arquivos antigos de um serviço para outro; com o `Mirror` e o
  `service` no anexo, um comando `boto storage copy <de> <para>` cabe numa
  proposta depois.
- URLs públicas permanentes e CDN.
- Spans próprios de storage no `:telemetry` além dos `http` que já existem.
- Limpeza automática de órfãos (job): depende do template `worker`.

## Alternativas descartadas

- **Tudo numa gem só, com o `aws-sdk-s3` opcional:** dependência que o
  gemspec não declara, `require` tardio e aviso especial no `boto check`; a
  gem `boto-rb-storage-s3` declara o SDK e a regra de gems que já existe
  resolve.
- **Uma gem `boto-rb-storage-r2`:** o R2 fala a API do S3; seria o mesmo
  cliente duas vezes. Só se justificaria com recurso próprio do R2 (bucket
  público com domínio da Cloudflare), fora desta proposta.
- **Cliente S3 próprio sobre `async-http`:** assinar SigV4 à mão é cripto de
  protocolo que o SDK já faz e testa; o `Net::HTTP` do SDK já cede a vez.
- **Tabela de blobs e anexos polimórficos:** duas
  tabelas, joins e callbacks para o caso comum de um arquivo por campo; o
  anexo como valor JSON no próprio model é explícito e sem mágica.
- **Schema que serializa o anexo em URL sozinho:** o serializador precisaria
  de config e de IO por request; o endpoint chama `storage.url`, explícito.
- **Banco (bytea/blob) como serviço da base:** incha o banco e os backups e
  segura a conexão durante a transferência; e a `boto-rb-orm` não lê um
  único valor em partes: o adapter do PostgreSQL recebe o resultado inteiro
  e o do SQLite entrega a linha inteira, então cada `bytea`/`blob` chega
  inteiro na memória. Fica para uma gem de terceiro, que a base comporta
  (serviço sem `signed_url`, servido pelo app). Para não carregar o arquivo
  inteiro, essa gem guarda em partes: uma linha por bloco (`file_id`,
  `position`, `data`), lidas com `substring`/`substr` por faixa de bytes,
  que os dois bancos têm.
- **Gravar no `put` com o nome do cliente:** fonte clássica de path
  traversal e colisão; o nome fica só como metadado.
- **Opções no `plugin.use :storage` do `config/plugins.rb`:** a config
  muda inteira por ambiente (de disco para S3), o que no `plugins.rb` pede
  a troca de todas as opções em cada arquivo de ambiente; o `storage.yml`
  mostra todos os serviços num lugar só.
- **Chaves de topo por ambiente (`development:`, `production:`), como no
  `database.yml`:** prende um serviço a um ambiente, então não dá para o
  `Mirror` citar outro serviço nem para um anexo antigo continuar lendo do
  serviço onde foi gravado depois de uma troca; os serviços com nome
  resolvem os dois.
- **Configuração dos serviços no `config/app.rb`:** a configuração fica no
  `config/storage.yml`, e o `config/app.rb` só escolhe o serviço com
  `app.storage :<nome do storage.yml>`. Pôr as chaves dos serviços no
  `app.rb` teria o mesmo problema dos ambientes, e o storage tem `start`,
  health check e rota, que é o que um plugin já tem.
