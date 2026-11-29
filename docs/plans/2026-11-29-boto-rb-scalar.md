# Gem `boto-rb-scalar` (proposta 0026)

Status: **em andamento**

## Objetivo

Plugin `:scalar` numa gem nova, com o Scalar vendorizado, servindo a UI em
`/scalar` ao lado do `:swagger_ui`.

## Fora de escopo

- Base comum entre `boto-rb-scalar` e `boto-rb-swaggerui`.
- UI própria do Boto.

## Task 1 (eu): esqueleto e vendor

- `boto plugin new boto-rb-scalar --plugin scalar` em `gems/`, alinhado ao
  monorepo como a `boto-rb-gateway` (gemspec, versão, Gemfile e Rakefile da
  raiz, LICENSE).
- `lib/tasks/vendor.rake` no molde da `boto-rb-swaggerui`: pacote
  `@scalar/api-reference`, só `dist/browser/standalone.js` e `LICENSE`,
  integridade conferida, `VERSION`.
- Rodar o vendor uma vez (versão 1.85.0, licença MIT; o tarball do npm é
  baixado e só o `standalone.js` fica em `vendor/scalar/`).

## Task 2: plugin, página e assets

- `lib/boto/scalar/{assets,page}.rb`, `lib/boto/plugins/scalar.rb`,
  `assets/boto.css` e `assets/ruby.svg`, seguindo o `:swagger_ui`: caminho
  `/scalar` (`path:`), guarda do `:openapi`, documento público ou `:basic`,
  endpoint no mesmo caminho é erro, tabela por prefixo de `SCRIPT_NAME`,
  `initializer.js` sem script inline, proxy e telemetria do Scalar
  desligados, `path` público.
- Testes do plugin, da página e dos assets.
- **Dependências:** Task 1.

## Task 3: core, gateway e convivência

- `:scalar` na `Boto::Plugin::ORDER`, depois do `:swagger_ui`.
- Conflito de caminho entre `:scalar` e `:swagger_ui` dá erro no boot.
- Painel `/_boto` e `services.json` com o link do Scalar.
- **Dependências:** Task 2 (o nome do plugin e o `path`).

## Fechamento (eu)

- CI (listas de teste e publicação), CHANGELOG, README e CLAUDE.md.
- Suítes com e sem YJIT.
- De ponta a ponta: solution com `app.use :scalar` e `:swagger_ui`, página
  aberta no navegador carregando o documento.
- Antes do release: pending trusted publisher da `boto-rb-scalar`.
