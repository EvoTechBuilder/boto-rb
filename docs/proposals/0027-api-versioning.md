# 0027 — Versionamento da API por caminho (`/v1`, `/v2`)

Status: **implementada**

## Problema

- Não há como manter duas versões de uma API no mesmo projeto. Hoje o dev
  escreveria `get "/v1/products"` à mão em cada endpoint, sem nada que ligue
  os endpoints de uma mesma versão.
- O OpenAPI sai num documento só, misturando as versões, sem marcar a antiga
  como obsoleta, e o Swagger UI e o Scalar não têm como escolher a versão.

## API pública

### A pasta define a versão

```
apps/catalogo/
├── endpoints/
│   ├── v1/products/show.rb          # Catalogo::V1::Products::Show  ->  GET /v1/products/:id
│   ├── v2/products/show.rb          # Catalogo::V2::Products::Show  ->  GET /v2/products/:id
│   └── sessions/create.rb           # Catalogo::Sessions::Create    ->  POST /sessions (sem versão)
└── schemas/
    ├── v1/product_schema.rb         # Catalogo::V1::ProductSchema
    └── v2/product_schema.rb         # Catalogo::V2::ProductSchema
```

```ruby
# apps/catalogo/endpoints/v2/products/show.rb
class Catalogo::V2::Products::Show < Boto::Endpoint
  get "/products/:id"                # a versão vem da pasta: a rota real é /v2/products/:id
  param :id, Integer
  returns Catalogo::V2::ProductSchema

  def call(id:) = ...
end
```

- **Convenção:** um endpoint cujo primeiro módulo depois do namespace do
  projeto é `V<número>` (`Catalogo::V2::...`) pertence a essa versão. A rota
  declarada ganha o prefixo `/v2` sozinha.
- **Sem versão:** endpoints fora de uma pasta `vN` (login, webhooks, health)
  continuam como hoje.
- **Rota já com o prefixo:** declarar `get "/v2/products"` dentro de `v2/` é
  erro no boot, para não gerar `/v2/v2/products`.
- **Schemas e operations:** podem ficar em `v1/` e `v2/` ou ser compartilhados
  fora delas. O nome no OpenAPI já inclui o módulo (`V2ProductSchema`), então
  as versões não colidem.

### Versões declaradas no `config/app.rb`

```ruby
Boto.configure do |app|
  app.api_version :v1, deprecated: true, sunset: "2027-06-30"
end
```

- **Opcional:** toda pasta `vN` existente já é uma versão ativa, sem declarar
  nada. O `api_version` só existe para marcar uma versão como obsoleta; a v2,
  ativa, não precisa aparecer.
- **Obsoleta (`deprecated: true`):**
  - as respostas dessa versão levam o header `Deprecation: true` (RFC 9745) e,
    com `sunset:`, o header `Sunset` (RFC 8594) com a data;
  - as operações dela saem com `deprecated: true` no OpenAPI.
- **Declarada sem pasta** (um `:v3` que não existe, um erro de digitação):
  erro no boot, com a lista das versões encontradas.

### OpenAPI por versão

| Caminho | Conteúdo |
|---|---|
| `/openapi.json` | o documento completo, com todas as versões e os caminhos com prefixo (`/v1/products/{id}`), como hoje |
| `/openapi/v1.json` | só a v1 e os endpoints sem versão; `info.version` = `v1`; os caminhos com o prefixo (`/v1/products/{id}`), como no completo |
| `/openapi/v2.json` | o mesmo para a v2 |

- **Com o `:openapi` (produção):** o `path:` continua sendo o do documento
  completo; os por versão ficam ao lado (`/openapi.json` → `/openapi/v2.json`)
  e seguem o mesmo `auth:`.
- **Caminhos com o prefixo, e não `servers: /v1`:** a primeira versão desta
  proposta tirava o `/v1` dos caminhos e o punha no `servers`. No teste de
  ponta a ponta, um endpoint sem versão (`GET /products`) saiu no documento da
  v1 sob `servers: /v1`, e um cliente chamaria `/v1/products`, que não existe.
  Com o prefixo no caminho, todo endpoint do documento sai com a URL certa.
- **Atrás do gateway:** o `servers` é o prefixo do gateway (`/catalogo`), como
  no documento completo.
- **Projeto sem versões:** nada muda, e não existe `/openapi/vN.json`.

### Swagger UI e Scalar

- **Seletor de versão:** com versões, o Swagger UI mostra um seletor (lista de
  documentos), e o Scalar mostra as versões como fontes. A versão mais nova
  abre por padrão.
- **Versão obsoleta:** aparece marcada como `(deprecated)` no seletor.

### CLI

```bash
boto openapi catalogo                 # documento completo, como hoje
boto openapi catalogo --api v1        # só a v1
boto g endpoint catalogo v2/products/show   # GET /v2/products/:id, pela convenção da 0024
```

- **Gerador de endpoint:** a pasta `vN` não entra na rota declarada, e a
  convenção de ações (0024) ignora o segmento da versão (`v2/products/show` →
  `get "/products/:id"`). Os schemas deduzidos são procurados primeiro em
  `schemas/v2/` e depois fora dela.
- **`boto g schema catalogo v2/product ...`** gera em `schemas/v2/`.

## Estrutura

```
gems/boto-rb/lib/boto/api_version.rb             # Data: nome, número, deprecated, sunset; versão de um endpoint pelo namespace
gems/boto-rb/lib/boto/configuration.rb           # app.api_version
gems/boto-rb/lib/boto/http/app.rb                # prefixo nas rotas, headers Deprecation/Sunset, /openapi/vN.json em development
gems/boto-rb/lib/boto/openapi.rb                 # documento filtrado por versão, com deprecated
gems/boto-rb/lib/boto/plugins/openapi.rb         # documentos por versão no plugin
gems/boto-rb-swaggerui/lib/boto/plugins/swagger_ui.rb, page.rb   # seletor (urls)
gems/boto-rb-scalar/lib/boto/plugins/scalar.rb, page.rb          # fontes (sources)
gems/boto-rb-cli/lib/boto/cli/commands/openapi.rb                 # --api
gems/boto-rb-cli/lib/boto/cli/support/endpoint_convention.rb      # segmento de versão
```

## Fase do roadmap

Fase 1/2: completa o OpenAPI e os endpoints antes do template `microservice`.

## Performance

- **Boot:** a versão de cada endpoint sai do nome da classe, uma vez; o
  prefixo entra na rota antes de o roteador compilar; um documento por versão
  é gerado uma vez (e por prefixo de `SCRIPT_NAME`, como hoje).
- **Por request:** nenhuma alteração no roteamento. Os headers de versão
  obsoleta são um Hash congelado por endpoint, montado no boot, e só existem
  nas rotas obsoletas.

## Segurança

- **Mesma proteção do documento:** os documentos por versão seguem o `auth:`
  do `:openapi`.
- **Versão obsoleta não desliga nada:** ela continua respondendo com os mesmos
  plugins; desativar é apagar a pasta.
- **Sem versão vinda do cliente:** a versão vem só do caminho registrado no
  boot; não há header ou parâmetro que mude o endpoint chamado.

## Compatibilidade

- **Minor, aditiva:** projetos sem pastas `vN` não mudam.
- **Atenção:** um projeto que já tem uma pasta `endpoints/v1/` com rotas
  `/v1/...` escritas à mão passa a dar erro de prefixo repetido no boot, com a
  dica de tirar o `/v1` da rota. Vai no CHANGELOG em Changed.
- **CHANGELOG:** Added: versões por pasta, `app.api_version`, headers
  `Deprecation`/`Sunset`, `/openapi/vN.json`, seletor no Swagger UI e no
  Scalar, `boto openapi --api`.

## Testes planejados

- **Rotas:** prefixo pela pasta, endpoints sem versão, prefixo repetido é
  erro, `HEAD` e 405 com versões.
- **`api_version`:** versões ativas sem declaração, obsoleta com e sem
  `sunset`, headers só nas rotas dela, declaração sem pasta.
- **OpenAPI:** documento completo com caminhos prefixados; por versão com só os
  endpoints dela e os sem versão, `servers`, `info.version`, `deprecated`; nomes
  de schema sem colisão; `SCRIPT_NAME`; plugin `:openapi` com `auth:`.
- **UIs:** seletor no Swagger UI e fontes no Scalar, com a versão nova primeiro
  e a obsoleta marcada.
- **CLI:** `boto openapi --api`, `boto g endpoint v2/...` e `boto g schema
  v2/...`.
- **De ponta a ponta:** projeto com v1 obsoleta e v2, `boto run`, `curl` nas
  duas versões (headers), documentos e o seletor no navegador.

## Alternativas descartadas

- **Versão por header (`Accept: application/vnd...;version=2`):** o pedido é
  por caminho, e versão no header não aparece no navegador nem no cache de
  proxies sem configuração.
- **`version :v2` declarado em cada endpoint:** repetiria em cada arquivo o
  que a pasta já diz.
- **Um projeto por versão (`catalogo_v1`, `catalogo_v2`):** duplica config,
  banco e deploy para manter duas rotas.
- **Só o documento completo:** clientes gerados (o futuro cliente TypeScript da
  `spa`) e as UIs precisam de um documento por versão.
