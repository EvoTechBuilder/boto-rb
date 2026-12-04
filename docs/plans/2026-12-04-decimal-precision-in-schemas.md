# Plano: precision e scale nos campos decimais

Status: concluído (2026-12-04)

Proposta aprovada: [0049](../proposals/0049-decimal-precision-in-schemas.md).

## Objetivo

`precision:`/`scale:` num campo `BigDecimal` passam a validar o valor (422
no schema e nos params, `Boto::Model::Invalid` no model) e a aparecer no
OpenAPI. O `boto g schema` passa a escrever `max:` e `precision:`/`scale:`,
como o `boto g model`.

## Fora de escopo

- Restrições em listas (`[BigDecimal]`, `[decimal{10,2}]`).
- Mudar os tipos do cliente TypeScript (o decimal segue `string`).
- Caso de 422 no teste gerado (o teste de schema segue um esqueleto).
- Arredondar valores.

## Decisões de desenho

- **Uma regra só:** `Boto::Types::DecimalDigits` valida as opções e o valor.
  O `Model::DatabaseOptions` deixa de validar `precision`/`scale` e passa a
  depender dela (pelo `Types.build`, que agora recebe as duas opções).
- **Contagem sem alocar:** `value.exponent` é o número de dígitos antes da
  vírgula (para `|value| >= 1`); casas decimais = `n_significant_digits -
  exponent` quando positivo. Zero e valores menores que 1 têm 0 dígitos
  inteiros. Zeros à direita não contam porque o `BigDecimal` os descarta.
- **`precision` sem `scale`:** `scale` vale 0.
- **OpenAPI:** `pattern` `^-?\d{1,<p-s>}(\.\d{1,<s>})?$` (com `scale: 0`,
  `^-?\d{1,<p>}$`), mais `x-boto-precision` e `x-boto-scale`. Com
  `precision == scale`, a parte inteira é `0` (`^-?0(\.\d{1,<s>})?$`).
- **Mensagens:** `"must have at most %d decimal places"` e
  `"must have at most %d digits before the decimal point"`.

## Tasks

### 1. `DecimalDigits` no core e nos tipos

- **Objetivo:** `field`/`param` com `BigDecimal, precision:, scale:` validam
  e documentam o valor.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/types/decimal_digits.rb` (novo):
    `DecimalDigits.build(type, precision:, scale:)` devolve `nil` sem
    opções; valida (só `BigDecimal`, `scale` sem `precision` é erro,
    `precision` inteiro positivo, `scale` inteiro de 0 a `precision`, as
    mesmas mensagens de hoje do `Model::DatabaseOptions`); `violation(value)`
    e `json_keywords`.
  - `gems/boto-rb/lib/boto/types.rb` e `types/scalar.rb`: `build` aceita
    `precision: nil, scale: nil` e passa ao `Constraints`.
  - `gems/boto-rb/lib/boto/types/constraints.rb`: `digits:` no
    `initialize`, somado ao `violation` (depois do bound) e ao
    `json_keywords`.
  - `gems/boto-rb/lib/boto.rb` (ou onde os tipos são requeridos): o
    `require` do arquivo novo, se não for Zeitwerk.
- **Testes:**
  - `gems/boto-rb/test/boto/types/decimal_digits_test.rb` (novo): opções
    inválidas; `12345678.99` passa e `123456789.0` e `1.234` falham em
    `(10,2)`; negativos; zero; `0.5`; `10.50` em `scale: 1`; `scale: 0`;
    `precision == scale`; `pattern` dos três formatos.
  - `gems/boto-rb/test/boto/schema_test.rb`: `coerce` levanta
    `Types::Invalid` com a mensagem; `precision:` em `String` falha na
    declaração.
  - `gems/boto-rb/test/boto/endpoint/params_test.rb`: param com
    `precision:` dá 422 com `{"param", "message"}`.
  - `gems/boto-rb/test/boto/openapi/generation_test.rb`: o campo sai com
    `pattern`, `x-boto-precision` e `x-boto-scale`; sem as opções, igual a
    hoje.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && timeout 300 bundle exec rake test`.

### 2. Model valida `precision`/`scale`

- **Objetivo:** `Boto::Model` com `precision:`/`scale:` recusa valores fora
  do limite, e a coluna da migration segue igual.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/model/field_declaration.rb`: passa
    `precision:`/`scale:` ao `Types.build`, além de guardar no `Definition`.
  - `gems/boto-rb/lib/boto/model/database_options.rb`: só o `text:`; a
    validação numérica sai (vem do `DecimalDigits`).
- **Testes:**
  - `gems/boto-rb/test/boto/model/field_declaration_test.rb`: as mensagens
    de opção inválida continuam as mesmas.
  - `gems/boto-rb/test/boto/model_test.rb`: `new(price: BigDecimal("1.234"))`
    levanta `Boto::Model::Invalid` com a mensagem do campo; valor no limite
    passa.
  - `gems/boto-rb-data`: a suíte inteira continua verde (colunas
    `decimal(10,2)`).
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && timeout 300 bundle exec rake test` e
  `cd gems/boto-rb-data && timeout 300 bundle exec rake test`.

### 3. `boto g schema` escreve as restrições

- **Objetivo:** `"name:string{120}" "price:decimal{10,2}"` gera
  `field :name, String, max: 120` e
  `field :price, BigDecimal, precision: 10, scale: 2`.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/generators/field_spec.rb`:
    `declaration` com os argumentos (`required: false` primeiro, depois as
    restrições); `constraints` público (string com tamanho -> `max: n`;
    decimal -> `precision: p, scale: s`; os outros, nada).
  - `gems/boto-rb-cli/lib/boto/cli/generators/model_field.rb`: reaproveita
    o `spec.constraints` e acrescenta só `text: true` para `text`; a saída do
    model não muda.
- **Testes:**
  - `gems/boto-rb-cli/test/boto/cli/generators/field_spec_test.rb`:
    `string{120}`, `decimal{10,2}`, `decimal{10,2}?` (com
    `required: false`), `text`, `string` sem tamanho.
  - `gems/boto-rb-cli/test/boto/cli/generators/model_field_test.rb`:
    continua igual.
  - `gems/boto-rb-cli/test/boto/cli/commands/generate/schema_test.rb`: o
    arquivo gerado tem as restrições.
- **Depende de:** nada (só gera texto).
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 4. Docs, tutorial e CHANGELOG (eu, fora de subagente)

- `site/guide/schemas.md` e `site/pt-BR/guide/schemas.md`: `precision:` e
  `scale:` na lista de restrições, a mensagem do 422 e o OpenAPI.
- `site/guide/database.md` e o par pt-BR: o model passa a validar.
- Tutorial: rodar o capítulo 5 de novo (`replay.sh`), atualizar
  `site/_tutorial/05-endpoints-and-schemas/` e os blocos das duas línguas
  (os schemas gerados ganham as restrições; os capítulos seguintes que
  copiam os arquivos, se mudarem).
- `CHANGELOG.md` em `[Unreleased]`: "Added" (opções no schema e params,
  OpenAPI, gerador) e "Changed" (model valida; linha a acrescentar nos
  schemas gerados antes).
- Prova do site (`.claude/rules/docs-site.md`), proposta e plano marcados
  como concluídos e `sync-claude-context`.
- **Depende de:** 1, 2 e 3.

## Execução

Tasks 1 e 3 em paralelo (gems e arquivos diferentes); depois a 2; depois a
4. Ao fim, suíte das 10 gems com e sem YJIT e o benchmark `db_schema`
(caminho do `coerce`).

## Resultado

- Suíte das 10 gems verde com e sem YJIT.
- Tutorial refeito inteiro com as gems do repositório (0.32.0): os schemas do
  capítulo 5 saem com `max: 120` e `precision: 10, scale: 2`, e os códigos de
  saída de todos os capítulos são os mesmos da rodada anterior.
- Benchmark (`run.rb --compare`, YJIT, base no commit anterior à mudança do
  core): alocações por request iguais em todos os cenários, req/s dentro do
  ruído. O p99 subiu em todos os cenários, inclusive no `hello` (que não passa
  pela coerção) e no Roda, com a máquina carregada; a medição direta do
  `coerce` (Integer, BigDecimal e String, 2 milhões de chamadas) deu o mesmo
  tempo nos dois commits.
- O teste do JSON Schema do campo ficou em `test/boto/types/decimal_digits_test.rb`,
  não em `openapi/generation_test.rb`.
