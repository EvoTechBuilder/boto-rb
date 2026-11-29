# Versionamento da API por caminho (proposta 0027)

Status: **em andamento**

## Objetivo

Endpoints em `endpoints/vN/` respondem em `/vN/...`, versões obsoletas
ganham `Deprecation`/`Sunset`, e o OpenAPI, o Swagger UI e o Scalar trabalham
com um documento por versão.

## Fora de escopo

- Versão por header ou por parâmetro.
- Remover automaticamente uma versão depois do `sunset`.

## Task 1: versões nas rotas (core)

- `lib/boto/api_version.rb`: versão de um endpoint pelo nome da classe (o
  módulo `V<n>` logo depois do namespace do projeto) e o `Data` da versão
  (nome, número, `deprecated`, `sunset`).
- `lib/boto/configuration.rb`: `app.api_version :vN, deprecated:, sunset:`
  (data ISO 8601), validado.
- `lib/boto/http/app.rb`: prefixo `/vN` na rota ao registrar; rota já com o
  prefixo é erro; versão declarada sem endpoints é erro com a lista; headers
  `Deprecation: true` e `Sunset` (data HTTP) nas respostas das versões
  obsoletas, com um Hash congelado montado no boot; `App#api_versions`.
- Testes; benchmark (caminho quente).
- **Dependências:** nenhuma.

## Task 2: OpenAPI por versão (core)

- `lib/boto/openapi.rb`: gerar o documento completo (como hoje, caminhos
  prefixados, `deprecated: true` nas operações obsoletas) e um por versão
  (endpoints dela mais os sem versão, caminhos sem prefixo, `info.version`
  = `vN`, `servers` com `/vN` somado ao `SCRIPT_NAME`).
- `lib/boto/http/app.rb` (development) e `lib/boto/plugins/openapi.rb`:
  servir `/openapi/vN.json` ao lado do documento completo, com o mesmo
  `auth:`; `documents` (nome, caminho, deprecated) para as UIs.
- **Dependências:** Task 1.

## Task 3a: seletor no Swagger UI

- `gems/boto-rb-swaggerui`: com versões, o initializer usa `urls` (versão mais
  nova primeiro, obsoleta com "(deprecated)" no nome); sem versões, igual a
  hoje.
- **Dependências:** Task 2.

## Task 3b: fontes no Scalar

- `gems/boto-rb-scalar`: com versões, a configuração usa `sources` (mesma
  ordem e marcação); sem versões, igual a hoje.
- **Dependências:** Task 2. Roda junto da 3a.

## Task 4: CLI

- `boto openapi <projeto> --api vN`.
- `EndpointConvention`: o segmento `vN` não entra na rota declarada, e os
  schemas deduzidos são procurados em `schemas/vN/` e depois fora.
- `boto g schema <projeto> vN/<nome>` gera em `schemas/vN/` (conferir).
- **Dependências:** Tasks 1 e 2. Roda junto das 3a e 3b.

## Fechamento (eu)

- CHANGELOG, README (seção de versões) e CLAUDE.md.
- Suítes com e sem YJIT e benchmark.
- De ponta a ponta: projeto com v1 obsoleta e v2, `boto run`, `curl` nas
  duas versões (headers), documentos e o seletor no navegador.
