# 0028 — Upload de arquivos com `Boto::FormFile`

Status: **aprovada** (marcel 2.1.0 conferido)

## Problema

- O core só lê corpo JSON (`Boto::RequestBody`). Hoje, para receber um
  arquivo, o endpoint lê `request.POST["file"]` do Rack: um Hash cru, sem
  tipo, sem validação e fora do OpenAPI.
- Não há limite de tamanho nem checagem de tipo do arquivo. Cada endpoint
  teria que fazer isso à mão, e a regra do Boto é que toda camada valida.
- O Swagger UI e o Scalar não mostram campo de arquivo, porque o documento não
  tem `multipart/form-data`.

## API pública

### Schema com arquivo

```ruby
# apps/catalogo/schemas/product_image_schema.rb
class Catalogo::ProductImageSchema < Boto::Schema
  field :image, Boto::FormFile, max: 5 * 1024 * 1024, types: %w[image/png image/jpeg image/webp]
  field :alt, String, max: 120, required: false
end
```

- **`Boto::FormFile`** é um tipo de campo como `Boto::Uuid` ou `BigDecimal`.
- **`max:` / `min:`** usam a unidade `bytes`, como `String` usa caracteres.
- **`types:`** lista os tipos MIME aceitos, qualquer tipo, com curinga
  (`image/*`). É obrigatório: um campo `Boto::FormFile` sem `types:` é erro
  no boot (sem default permissivo).
- **Vários arquivos:** `field :photos, [Boto::FormFile], max: 10, types: [...]`
  usa a lista que já existe (`max:` da lista conta itens; o tamanho de cada
  arquivo vem do limite global ou de `file_max:`).

### Detecção automática do tipo

Qualquer tipo MIME passado em `types:` é conferido pelo conteúdo, sem
cadastro:

```ruby
field :resume, Boto::FormFile, types: %w[application/pdf application/vnd.openxmlformats-officedocument.wordprocessingml.document]
field :photo,  Boto::FormFile, types: %w[image/*]
field :sheet,  Boto::FormFile, types: %w[text/csv application/vnd.ms-excel]
```

- **Base de assinaturas:** a gem `marcel` (`~> 2.1`) (a mesma do Active Storage, Ruby
  puro, sem extensão nativa), que embute a base de magic bytes do Apache Tika:
  mais de mil tipos, mantida fora do Boto. É a única dependência nova do core.
- **Como decide**, nesta ordem:
  1. Detecta o tipo **só pelos bytes** (sem o nome e sem o `Content-Type` do
     cliente). Se a base reconhece o arquivo, o tipo detectado tem de estar
     em `types:`, por igualdade ou curinga (`image/*`). Um DOCX é detectado
     como DOCX, não como ZIP, então `application/zip` não aceita DOCX.
     Conferido com o marcel 2.1.0: PNG, JPEG, PDF, ZIP, DOCX e XLSX saem
     certos só pelos bytes; CSV sai `application/octet-stream` (vai para o
     passo 2).
  2. Se os bytes não dizem nada (formatos de texto: CSV, JSON, XML, TXT), o
     tipo vem da extensão do nome, e o conteúdo tem de ser texto (UTF-8 válido
     e sem byte nulo). Um binário com nome `.csv` é recusado.
  3. O `Content-Type` enviado pelo cliente nunca decide; só sai no
     `content_type` quando bate com o detectado.
- **No boot:** um tipo em `types:` que a base não conhece é erro, com a dica
  de usar `app.file_type` (abaixo). Um erro de digitação (`image/pgn`) não
  vira "aceita nada" em silêncio.

### Tipos que a base não conhece e conjuntos (opcional)

Só para formatos próprios ou raros. O caso comum não precisa de nada aqui.

```ruby
# apps/rh/config/app.rb
Boto.configure do |app|
  app.file_type "application/x-rh-export", signature: "RHX1", extensions: %w[rhx]
  app.file_type "application/x-legacy", check: ->(io) { io.read(4) == "LGC\x00".b }

  # conjuntos nomeados, fixos ou vindos do env do projeto (resolvidos no boot)
  app.file_types :attachments, %w[application/pdf image/*]
  app.file_types :avatar, app.env.fetch("AVATAR_TYPES", "image/png,image/jpeg").split(",")
end

field :resume, Boto::FormFile, types: :attachments
```

- **Resolvido no boot:** o conjunto pode mudar por ambiente via env, mas é
  congelado uma vez e não muda em execução. Um tipo desconhecido vindo do env
  é erro no boot.

### Endpoint

```ruby
# apps/catalogo/endpoints/products/images/create.rb
class Catalogo::Products::Images::Create < Boto::Endpoint
  post "/products/:id/images"
  param :id, Integer
  body Catalogo::ProductImageSchema
  returns Catalogo::ImageSchema

  def call(id:, body:)
    body.image.filename      # "foto.png", já sanitizado
    body.image.content_type  # "image/png", conferido pelo conteúdo
    body.image.size          # 48_213
    body.image.open { |io| storage.put(io) }
  end
end
```

- **Sem DSL nova no endpoint:** um `body` cujo schema tem um campo
  `Boto::FormFile` aceita `multipart/form-data` (e só ele). Os demais campos
  do schema vêm das partes de texto do formulário, com a mesma coerção da
  query string.
- **`Boto::FormFile`** (imutável): `filename`, `content_type`, `size`,
  `path`, `read`, `open { |io| }`. O arquivo é um Tempfile apagado no fim do
  request; para guardar, o endpoint copia (ou passa a uma operation).

### Limite global

```ruby
# apps/catalogo/config/app.rb
Boto.configure do |app|
  app.uploads max_size: 20 * 1024 * 1024   # corpo multipart inteiro; padrão 10 MiB
end
```

### Erros

| Caso | Resposta |
|---|---|
| Corpo maior que `max_size` | 413, antes de ler o corpo todo |
| `Content-Type` diferente de multipart num body com arquivo | 415 |
| Arquivo acima de `max:`, tipo fora de `types:`, campo faltando | 422 com o `param` (`image`) |

### OpenAPI

```json
"requestBody": {
  "content": {
    "multipart/form-data": {
      "schema": { "$ref": "#/components/schemas/ProductImageSchema" },
      "encoding": { "image": { "contentType": "image/png, image/jpeg, image/webp" } }
    }
  }
}
```

- O campo sai como `{ "type": "string", "format": "binary" }`; o Swagger UI e
  o Scalar mostram o seletor de arquivo.

### Testes do dev

```ruby
file = Rack::Multipart::UploadedFile.new("test/fixtures/foto.png", "image/png")
response = Rack::MockRequest.new(APP).post("/products/1/images", params: { image: file, alt: "Frente" })
```

- O próprio Rack monta o multipart quando `params:` tem um `UploadedFile`;
  não há helper novo.

## Estrutura

```
gems/boto-rb/lib/boto/form_file.rb                 # Data imutável: filename, content_type, size, path, read, open
gems/boto-rb/lib/boto/form_file/sniffer.rb         # tipo MIME pelos bytes (marcel) + regra de texto
gems/boto-rb/boto-rb.gemspec                       # dependência marcel
gems/boto-rb/lib/boto/form_file/filename.rb        # sanitização do nome
gems/boto-rb/lib/boto/http/multipart_body.rb       # limite, parse via Rack::Multipart, limpeza dos tempfiles
gems/boto-rb/lib/boto/types/scalar.rb              # definição de Boto::FormFile (unit: :bytes)
gems/boto-rb/lib/boto/types/coercion.rb            # coerção do Hash do Rack para FormFile + types:
gems/boto-rb/lib/boto/form_file/type_registry.rb   # tipos extras e conjuntos do projeto, congelados no boot
gems/boto-rb/lib/boto/configuration.rb             # app.uploads, app.file_type, app.file_types
gems/boto-rb/lib/boto/http/app.rb                  # body multipart quando o schema tem FormFile
gems/boto-rb/lib/boto/openapi/operation.rb         # multipart/form-data, encoding
```

## Fase do roadmap

Fase 1: completa schemas e OpenAPI. O armazenamento (disco, S3, URL
pré-assinada) fica para uma gem `boto-rb-storage`, fora desta proposta.

## Performance

- **Boot:** o schema sabe, uma vez, se tem campo `FormFile`; a rota já guarda
  qual leitor de corpo usar (JSON ou multipart). Sem custo para endpoints JSON.
- **Por request:** só endpoints com arquivo pagam o parse multipart do Rack,
  que grava as partes em Tempfile (sem carregar o arquivo na memória). O
  sniffer lê só os primeiros bytes de cada arquivo.

## Segurança

- **Tamanho:** `max_size` global (padrão 10 MiB) é conferido pelo
  `Content-Length` e durante a leitura (o corpo é lido por um IO limitado),
  então um corpo gigante não chega ao disco. Os limites de partes do Rack
  (`RACK_MULTIPART_PART_LIMIT` e afins) continuam valendo.
- **Tipo pelo conteúdo:** o `Content-Type` da parte vem do cliente e não é
  confiável. O tipo é detectado pelos bytes com a base do `marcel`, sem dar a
  ela o nome nem o tipo declarado (que o cliente controla). Só formatos de
  texto, que não têm assinatura, usam a extensão, e mesmo assim o conteúdo
  tem de ser texto.
- **Dependência nova (`marcel`):** Ruby puro, licença MIT (a base do Tika é
  Apache 2.0), mantida pelo time do Rails. Fica fixada com `~>` no gemspec.
- **`check:` do projeto:** recebe só o IO do arquivo já limitado por `max:`;
  uma exceção nele conta como tipo recusado (422), nunca como 500 com
  detalhes.
- **Limite da detecção:** magic bytes provam o formato, não que o arquivo é
  inofensivo (um PDF válido pode ter JavaScript). Antivírus e reprocessamento
  de imagens ficam com quem armazena (futura `boto-rb-storage`).
- **Nome do arquivo:** sem diretórios (`../`), sem bytes de controle, limitado
  a 255 bytes. Nunca vira caminho: o Tempfile tem nome aleatório.
- **Limpeza:** os Tempfiles são apagados no fim do request, inclusive com erro.
- **`types:` obrigatório:** não existe "aceita qualquer coisa" por omissão.
- **CSRF:** um formulário multipart vindo do navegador é um "simple request";
  nos projetos com cookies, o `:csrf` (template web) já cobre. APIs com bearer
  token não são afetadas.

## Compatibilidade

- **Minor, aditiva:** nenhum endpoint existente muda. Endpoints sem arquivo
  continuam só com JSON.
- **CHANGELOG (Added):** `Boto::FormFile`, `types:`, `app.uploads`,
  multipart no OpenAPI.

## Testes planejados

- **FormFile:** atributos, imutabilidade, `open`/`read`.
- **Detecção:** PNG, JPEG, PDF, DOCX, XLSX e ZIP pelos bytes; um ZIP renomeado
  para `.png` e com `Content-Type: image/png` é recusado; DOCX aceito por
  `types:` com o tipo DOCX e recusado por `application/zip`; `image/*`; CSV
  por extensão, recusado se tiver byte nulo; tipo desconhecido da base em
  `types:` é erro no boot.
- **Tipos do projeto:** `signature:` com e sem `offset:`, `check:` que aceita,
  recusa e lança; conjunto fixo e vindo do env; conjunto inexistente, tipo sem
  assinatura e tipo desconhecido no env dão erro no boot; `extensions:`.
- **Nome:** `../../etc/passwd`, bytes de controle, nome longo.
- **Pilha (`Rack::MockRequest`):** upload válido; 413 por `Content-Length` e
  por corpo sem `Content-Length`; 415 com JSON num body com arquivo; 422 por
  tamanho, tipo e campo faltando; lista de arquivos; Tempfile apagado depois do
  request, com e sem erro.
- **OpenAPI:** `multipart/form-data`, `format: binary`, `encoding`.
- **Ponta a ponta:** `boto run`, `curl -F`, e o upload pelo Swagger UI e pelo
  Scalar.

## Alternativas descartadas

- **`param :image, Boto::FormFile`:** params vêm do caminho e da query; o
  arquivo vem do corpo, então pertence ao schema do `body`.
- **DSL `form Schema` no endpoint:** o `body` já diz de onde vêm os dados; o
  tipo do conteúdo sai do schema.
- **Confiar no `Content-Type` da parte:** o cliente escolhe esse valor.
- **Tabela própria de assinaturas:** obrigaria cadastrar cada tipo e manter
  uma base que o Tika já mantém.
- **libmagic (`ruby-filemagic`):** extensão nativa e biblioteca do sistema na
  imagem Docker.
- **Passar o nome e o `Content-Type` ao `marcel`:** ele usa as dicas para
  desempatar, e o cliente controlaria o resultado.
- **Guardar o arquivo no core (disco/S3):** é infraestrutura, vai para a
  futura `boto-rb-storage`.
- **`Boto::FormFile` no `Boto::Model`:** model representa a linha do banco;
  ele guarda a chave do arquivo armazenado (`String`), não o upload.
