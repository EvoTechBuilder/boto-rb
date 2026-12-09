# Plano: arquivos estáticos do projeto web (`src/assets/`)

Status: concluído

Proposta: [0060](../proposals/0060-web-static-assets.md) (aprovada).

## Objetivo

Projetos web servem imagens, ícones e fontes de `src/assets/` em
`GET /boto-web/assets/:name`, com `asset_path` no layout e cache pelo
conteúdo.

## Fora de escopo

- `asset_path` em views e componentes (só o layout tem o request).
- Subpastas de `src/assets/` (fora o `hooks/`, que já tem rota).
- Compressão das respostas e uploads de usuário.

## Tasks

### 1. `ProjectAssets`

- **Objetivo:** `Boto::Web::ProjectAssets.new(directory:, reload: false,
  mtime: File.method(:mtime))`: no boot lê os arquivos do primeiro nível de
  `directory` com nome `\A[a-z0-9_-]+\.(svg|png|jpg|jpeg|gif|webp|avif|ico|woff2)\z`
  (sem `application.css`, subpastas e outros nomes); guarda corpo
  congelado, `content-type` (tabela fixa por extensão) e digest (16
  primeiros hex do SHA-256). Arquivo acima de 2 MiB levanta
  `Boto::Web::ProjectAssets::TooLargeError` com o nome. Pasta inexistente
  vale como vazia.
  - `#call(env)` (nome em `env[Boto::App::PATH_PARAMS_KEY][:name]`): 404 em
    texto para nome fora do padrão ou não carregado; 200 com o corpo,
    `content-type`, `x-content-type-options: nosniff` e `cache-control`
    `public, max-age=31536000, immutable` quando `QUERY_STRING` é
    `v=<digest>`, senão `no-cache`; `.svg` com `content-security-policy:
    default-src 'none'; style-src 'unsafe-inline'; sandbox`. Headers como
    Hashes congelados por arquivo, montados no boot.
  - `#path(name, script_name:)` →
    `"#{script_name}/boto-web/assets/#{name}?v=#{digest}"`; nome não
    carregado levanta `Boto::Web::MissingAssetError` com o nome e a pasta.
  - `reload: true` (development): a cada `#call`/`#path`, relê o arquivo
    cujo `mtime` mudou e acha arquivo novo (como o `StaticFile`).
- **Arquivos:** `gems/boto-rb-web/lib/boto/web/project_assets.rb`,
  `gems/boto-rb-web/lib/boto/web/missing_asset_error.rb`,
  `gems/boto-rb-web/test/boto/web/project_assets_test.rb`.
- **Testes:** tipos aceitos e recusados; subpasta e `application.css`
  ignorados; 2 MiB; 200/404; `immutable` x `no-cache`; CSP só no SVG;
  `nosniff`; `path` com e sem `script_name`; `MissingAssetError`; reload
  (arquivo alterado muda o digest, arquivo novo aparece) com `mtime`
  injetado.
- **Comando:** `cd gems/boto-rb-web && bundle exec ruby -Ilib -Itest
  test/boto/web/project_assets_test.rb`
- **Depende de:** nada.

### 2. Rota e `asset_path` no layout

- **Objetivo:** `Runtime.build` monta `ProjectAssets` com
  `layout.assets_root` (sem layout, pasta inexistente) e `reload:` em
  development, exposto em `runtime.assets`; `AppExtension` registra
  `builder.raw("GET", "/boto-web/assets/:name", runtime.assets.method(:call))`;
  `Layouts#context(title:, head:, asset_path:)` e
  `Layouts::Context#asset_path(name)` chamam um callable recebido
  (o `PageDocument` passa `->(name) { runtime.assets.path(name,
  script_name: env["SCRIPT_NAME"].to_s) }`). O `MINIMAL` não muda.
- **Arquivos:** `gems/boto-rb-web/lib/boto/web/runtime.rb`,
  `app_extension.rb`, `layouts.rb`, `layouts/context.rb`,
  `page_document.rb` e os testes `layouts_test.rb`, `layout_app_test.rb`,
  `app_extension_test.rb`.
- **Testes:** layout com `asset_path` gera a URL com `?v=`; sob
  `SCRIPT_NAME` (gateway) leva o prefixo; nome inexistente levanta
  `MissingAssetError`; a rota responde a imagem do projeto (integração com
  um app de teste); `/boto-web/hooks/` e o runtime seguem respondendo.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test`
- **Depende de:** 1.

### 3. `boto check`

- **Objetivo:** aviso `Warnings::UnservedAsset` para arquivo do primeiro
  nível de `src/assets/` de um projeto web com extensão fora da lista
  (fora `application.css`), e falha `Warnings::MissingAsset` para
  `asset_path("<literal>")` em `src/views/_layouts/*.html.erb` cujo
  arquivo não existe em `src/assets/`, com arquivo e linha; lido dos
  arquivos, sem carregar o código, como o `OrphanTemplate` e o
  `ViewLayer`.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/warnings/unserved_asset.rb`,
  `missing_asset.rb`, `gems/boto-rb-cli/lib/boto/cli/commands/check.rb` e
  os testes em `gems/boto-rb-cli/test/`.
- **Testes:** aviso com `.txt` e sem aviso com `.png`; falha com nome
  inexistente, passa com nome existente; projeto não web não é olhado.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`
- **Depende de:** nada (lista de extensões copiada da task 1, com
  comentário apontando para `ProjectAssets`).

### 4. Fechamento (sem subagente)

- Site nas duas línguas: "Imagens e fontes" no guia de views e o
  `asset_path` na referência; CHANGELOG em `Unreleased`/`Added`; suíte
  completa com YJIT ligado e desligado; `sync-claude-context`.
- **Depende de:** 1 a 3.

## Ordem

(1 → 2) e 3 em paralelo → 4.
