# Upload de arquivos com `Boto::FormFile` (proposta 0028)

Status: **em andamento** (Tasks 1 a 4 concluídas: 2213aa0, 74b1bf7, 55523b6, 6a1f2ed; `extensions:` do `file_type` fica para a Task 5)

## Objetivo

Um `body` cujo schema tem campos `Boto::FormFile` aceita
`multipart/form-data`, com limite de tamanho, tipo conferido pelos bytes
(marcel) e OpenAPI `multipart/form-data`.

## Fora de escopo

- Armazenamento (disco, S3, URL pré-assinada): futura `boto-rb-storage`.
- `Boto::FormFile` em `Boto::Model` e em `param`.
- Helper de teste próprio: o `Rack::Multipart::UploadedFile` já monta o
  multipart no `Rack::MockRequest`.

## Task 1 (eu): dependência

- `gems/boto-rb/boto-rb.gemspec`: `spec.add_dependency "marcel", "~> 2.1"`.
- `Gemfile.lock` e `benchmarks/Gemfile.lock` (`bundle lock`), mantendo as
  plataformas `ruby` e `x86_64-linux`.
- **Teste:** suíte do core verde.

## Task 2: `Boto::FormFile`, nome e detecção

- **Arquivos:**
  - `gems/boto-rb/lib/boto/form_file.rb`: valor imutável (`filename`,
    `content_type`, `size`, `path`, `read`, `open { |io| }`), criado a partir
    do Hash que o `Rack::Multipart` devolve (`:filename`, `:type`,
    `:tempfile`).
  - `gems/boto-rb/lib/boto/form_file/filename.rb`: `Filename.sanitize(name)`
    tira diretórios, bytes de controle e limita a 255 bytes.
  - `gems/boto-rb/lib/boto/form_file/sniffer.rb`:
    - `Sniffer.detect(io, filename:, extra_types:)` usa
      `Marcel::MimeType.for(io)` **só com o IO**;
    - com `application/octet-stream`, cai para a extensão
      (`Marcel::MimeType.for(extension:)`), só para tipos `text/*`,
      `application/json` e `application/xml`, e exige UTF-8 válido e sem byte
      nulo nos primeiros 8 KiB;
    - os `extra_types` (task 3) entram antes do marcel.
  - `Sniffer.match?(detected, patterns)`: igualdade ou curinga `tipo/*`.
- **Testes** (`test/boto/form_file_test.rb`, `test/boto/form_file/*_test.rb`),
  com fixtures geradas no próprio teste (bytes de PNG, JPEG, PDF, ZIP e um
  DOCX montado com `zlib`/arquivo pronto em `test/fixtures/`):
  - um ZIP com nome `.png` é detectado como ZIP;
  - DOCX detectado como DOCX, e `application/zip` não casa com ele;
  - CSV por extensão, e CSV com byte nulo é recusado;
  - `image/*`;
  - `../../etc/passwd`, bytes de controle e nome longo.
- **Dependências:** Task 1.

## Task 3: tipos do projeto e `app.uploads`

- **Arquivos:**
  - `gems/boto-rb/lib/boto/form_file/type_registry.rb`: tipos extras
    (`signature:` com `offset:`, ou `check:`; `extensions:`) e conjuntos
    nomeados; `resolve(types)` devolve a lista final congelada, ou lança
    `ArgumentError` para conjunto inexistente ou tipo que nem o marcel
    (`Marcel::TYPE_EXTS`) nem o registro conhecem (curingas `tipo/*` são
    aceitos).
  - `gems/boto-rb/lib/boto/configuration.rb`: `app.uploads max_size:`
    (padrão 10 MiB), `app.file_type`, `app.file_types`; tudo congelado no
    boot.
- **Testes:** registro e resolução, conjunto vindo de lista do env, erros com
  a lista de conhecidos, configuração imutável depois do boot.
- **Dependências:** Task 2 (o `check:` e a `signature:` são usados pelo
  `Sniffer` através de `extra_types`).

## Task 4: tipo de campo `Boto::FormFile` no schema

- **Arquivos:**
  - `gems/boto-rb/lib/boto/types/file.rb`: tipo de campo com `min:`/`max:` em
    bytes e `types:` (lista ou símbolo, obrigatório, guardado como declarado).
    Coerce recebe um `Boto::FormFile` (já montado pelo leitor multipart) e
    confere só o tamanho.
  - `gems/boto-rb/lib/boto/types.rb`, `types/list.rb`: `types:` passa pelo
    `field`; `types:` em campo que não é `FormFile` é erro;
    `[Boto::FormFile]` funciona na lista.
  - `Boto::Schema.form_file_fields` / `form_file?`: só campos de primeiro
    nível (multipart é plano); `FormFile` em schema aninhado é erro.
  - JSON Schema do campo: `{ "type": "string", "format": "binary" }`.
- **Mudança de desenho:** o tipo não é conferido no `coerce`. O App resolve
  os `types:` de cada campo com o registro no boot e confere o tipo detectado
  depois do coerce (Task 5), sem estado mutável nos tipos.
- **Dependências:** Tasks 2 e 3.

## Task 5: corpo multipart no `Boto::App`

- **Arquivos:**
  - `gems/boto-rb/lib/boto/http/multipart_body.rb`: confere
    `CONTENT_LENGTH` e lê por um IO limitado a `max_size` (413); exige
    `multipart/form-data` (415); `Rack::Multipart.parse_multipart`; devolve
    o Hash e a lista dos tempfiles. Cada parte de arquivo vira
    `Boto::FormFile` com o tipo de `Sniffer.detect(extra_types:)` antes do
    coerce, e o `extensions:` do `app.file_type` é conferido aqui.
  - `gems/boto-rb/lib/boto/http/app.rb`: no boot, para cada `body_schema`
    com `form_file?`, resolve os `types:` de `form_file_fields` com o
    `file_type_registry` (erro no boot) e a rota guarda o leitor multipart;
    depois do coerce, confere o tipo de cada arquivo com `Sniffer.match?`
    (422 com o nome do campo);
    no request, coerce e apaga os tempfiles no `ensure`.
- **Testes** (`Rack::MockRequest` com `Rack::Multipart::UploadedFile`):
  upload válido; 413 com e sem `Content-Length`; 415 com JSON; 422 por
  tamanho, tipo e campo faltando; tempfile apagado com sucesso e com erro;
  endpoint JSON sem mudança.
- **Dependências:** Task 4.

## Task 6: OpenAPI

- **Arquivos:** `gems/boto-rb/lib/boto/openapi/operation.rb`: com
  `form_file?`, `requestBody` em `multipart/form-data` e `encoding` com os
  tipos de cada campo; 413 e 415 nas respostas de erro.
- **Testes:** em `test/boto/openapi_test.rb` (ou arquivo novo
  `openapi_form_file_test.rb`).
- **Dependências:** Task 4. Pode rodar em paralelo com a Task 5.

## Fechamento (eu)

- CHANGELOG (Added), README (seção de upload), CLAUDE.md (`Boto::FormFile`),
  AGENTS.md gerado (uma linha nas diretrizes de schema).
- Suítes de todas as gems com e sem YJIT; alocações do caminho JSON sem
  mudança (`benchmarks/allocations.rb`).
- De ponta a ponta: solution nova, endpoint com `Boto::FormFile`, `boto run`,
  `curl -F` válido, ZIP renomeado para `.png` recusado, e upload pelo Swagger
  UI e pelo Scalar.
