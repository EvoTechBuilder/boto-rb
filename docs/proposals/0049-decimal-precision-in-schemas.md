# 0049: precision e scale nos campos decimais

Status: implementada

## Problema

`boto g schema sales product "name:string{120}" "price:decimal{10,2}"` gera:

```ruby
field :name, String
field :price, BigDecimal
```

O `120` e o `10,2` se perdem. O gerador de model escreve `max: 120` e
`precision: 10, scale: 2`, mas o de schema escreve só nome e tipo
(`FieldSpec#declaration`). E, mesmo escrito à mão, `precision:`/`scale:` não
existem no `Boto::Schema`: `Types.build` recusa a opção. Hoje elas só moldam a
coluna do banco no `Boto::Model` (`Model::DatabaseOptions`), sem conferir o
valor.

Resultado: uma API declara um preço `decimal(10,2)` no banco e aceita
`"12.345"` ou `"123456789012"` na entrada. No Postgres o insert falha com
erro de banco (500); no SQLite o valor é gravado como veio. O erro certo é um
422 na entrada, com o campo e a regra.

## API pública

### Schema e params

```ruby
class Sales::ProductSchema < Boto::Schema
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
  field :discount, BigDecimal, precision: 5, scale: 2, min: 0, max: 100
end

class Sales::Products::Search < Boto::Endpoint
  get "/products"
  param :max_price, BigDecimal, precision: 10, scale: 2, required: false
  # ...
end
```

- `precision:` é o total de dígitos; `scale:`, quantos deles ficam depois da
  vírgula (mesmo sentido do SQL e do model). `scale:` sem `precision:` é
  erro; `precision:` sem `scale:` vale `scale: 0`.
- Valem as regras do `Model::DatabaseOptions`, agora no tipo: só
  `BigDecimal`, `precision` inteiro positivo, `scale` inteiro de 0 a
  `precision`. Opção errada falha no boot, com `ArgumentError`.
- A validação acontece depois da coerção, como `min:`/`max:`. Zeros à
  direita não contam (`"10.50"` passa em `scale: 1`, porque é `10.5`). O
  valor não é arredondado: passou do limite, é 422.

A resposta é o 422 de sempre (`application/problem+json`), com o campo no
`errors`:

```json
"errors": [{ "param": "price", "message": "must have at most 2 decimal places" }]
```

As mensagens:

- `"must have at most 2 decimal places"` (passou do `scale`);
- `"must have at most 8 digits before the decimal point"` (passou de
  `precision - scale`).

### OpenAPI e cliente TypeScript

O decimal já sai como `{"type": "string", "format": "decimal"}` (para não
perder precisão num float). Com `precision`/`scale`, ganha o `pattern`
equivalente e as duas extensões:

```json
{
  "type": "string",
  "format": "decimal",
  "pattern": "^-?\\d{1,8}(\\.\\d{1,2})?$",
  "x-boto-precision": 10,
  "x-boto-scale": 2
}
```

O `pattern` descreve a forma em texto que o Boto devolve e aceita;
`minimum`/`multipleOf` não valem para `type: string`. O cliente TypeScript
continua com `string` (nada muda nos tipos gerados). Com `scale: 0`, o
pattern é `^-?\d{1,10}$`.

### Model

```ruby
class Sales::Product < Boto::Model
  field :price, BigDecimal, precision: 10, scale: 2
end

Sales::Product.new(price: BigDecimal("12.345"))
# => Boto::Model::Invalid: price must have at most 2 decimal places
```

O model passa a conferir o valor com as mesmas regras, além de moldar a
coluna. Assim o erro aparece antes do banco, igual no Postgres e no SQLite.
Esta é a decisão que a proposta pede: a alternativa é o model seguir só
definindo a coluna (veja Alternativas).

### Geradores

```bash
bin/boto g schema sales product "id:integer" "name:string{120}" "price:decimal{10,2}"
```

```ruby
class Sales::ProductSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
```
{: data-file="apps/sales/src/schemas/product_schema.rb" }

- `boto g schema` passa a escrever as mesmas restrições do model: `max:`
  para `string{n}` e `precision:`/`scale:` para `decimal{p,s}`. `text` segue
  sem restrição no schema.
- O teste gerado continua com os dois casos para preencher (entrada válida e
  inválida), como hoje.

## Estrutura

- **`gems/boto-rb`:**
  - `types/decimal_digits.rb` (nova, `Boto::Types::DecimalDigits`): valida
    as opções no `initialize`, monta as mensagens e o `pattern` uma vez e
    responde `violation(value)` contando os dígitos pelo `BigDecimal#split`
    e `#exponent`, sem alocar strings.
  - `types/scalar.rb` e `types.rb`: `build` aceita `precision:`/`scale:` e
    passa ao `Constraints`.
  - `types/constraints.rb`: guarda o `DecimalDigits` e o soma ao
    `violation` e ao `json_keywords`.
  - `model/database_options.rb`: a validação de `precision`/`scale` sai
    daqui e passa a usar a do `DecimalDigits` (uma regra só).
  - `model/field_declaration.rb`: repassa `precision`/`scale` ao
    `Types.build` também.
- **`gems/boto-rb-cli`:**
  - `generators/field_spec.rb`: `declaration` passa a escrever as restrições
    (a lógica de `ModelField#constraints` sobe para o `FieldSpec`, e o
    `ModelField` acrescenta só o `text: true`).

## Fase do roadmap

Fase 4 (geradores e acabamento antes do beta); entra numa minor (0.33.0).

## Performance

- **Boot:** opções validadas e `pattern` montado uma vez por campo.
- **Por request:** só campos com `precision`/`scale` pagam a checagem: duas
  comparações de inteiros depois da coerção, sem alocar. Os outros campos não
  mudam (o `DecimalDigits` é `nil`). O benchmark `db_schema` confere.

## Segurança

- Limitar os dígitos fecha a entrada de números enormes (`"9" * 10_000`), que
  hoje passam pela coerção e chegam ao banco. O `DECIMAL_FORMAT` da coerção
  segue igual.
- Default: sem `precision`/`scale`, nada muda.

## Compatibilidade

- Minor (0.33.0). Para quem não usa as opções, nada muda.
- **Mudança de comportamento no model:** um `field ..., BigDecimal,
  precision:, scale:` passa a recusar valores fora dos limites, que antes o
  SQLite gravava. Vai no CHANGELOG em "Changed", com a correção (ajustar a
  `precision` ou arredondar antes de criar o model).
- Schemas gerados antes da 0.33 seguem como estão; o CHANGELOG mostra a
  linha a acrescentar.

## Testes planejados

- `DecimalDigits`: opções inválidas (`scale` sem `precision`, `scale >
  precision`, `precision` zero, tipo que não é `BigDecimal`); valores no
  limite, uma casa a mais, um dígito inteiro a mais, negativos, zero, zeros à
  direita, `scale: 0`; o `pattern` gerado.
- `Schema` e `Endpoint::Params`: 422 com a mensagem certa; OpenAPI com
  `pattern` e as extensões.
- `Model`: valor fora do limite levanta `Invalid`; migration segue com a
  coluna `decimal(10,2)`.
- Geradores: `boto g schema` com `string{120}` e `decimal{10,2}` escreve as
  restrições; `boto g model` segue igual.
- Cliente TypeScript: os tipos gerados não mudam (teste de snapshot
  existente).

## Desvios antes do plano

- **Sem o caso de 422 no teste gerado:** o teste de schema gerado é um
  esqueleto com `flunk` para o usuário preencher; montar uma entrada válida
  para os outros campos só para testar uma restrição não cabe nele.
- **Só o `boto g schema`:** o `boto g endpoint` não escreve schemas (os
  campos dele são os params do caminho), então não entra.

## Alternativas descartadas

- **Model só define a coluna, sem validar:** o mesmo número passaria no
  SQLite e daria 500 no Postgres; a regra ficaria duplicada entre schema e
  banco.
- **Arredondar em vez de recusar:** muda o dado em silêncio (dinheiro).
- **`minimum`/`maximum`/`multipleOf` no OpenAPI:** não valem para
  `type: string`, que é como o decimal trafega.
- **Opção `digits: [10, 2]`:** foge do nome que o model e o SQL já usam.
- **Restrições em listas (`[decimal{10,2}]`):** fora desta proposta; a lista
  segue sem `precision`.
