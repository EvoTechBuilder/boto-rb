---
title: Endpoints e schemas
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/endpoints-and-schemas/
nav_order: 5
---

# Endpoints e schemas

Neste capítulo você gera os endpoints de produtos (listar, mostrar e criar), os schemas de entrada e saída, e escreve o corpo de cada um. Você também vê os erros 404 e 422 que o Boto devolve sozinho.

## Passo 1: ver as opções do gerador

```bash
bin/boto help generate
```

```text
Usage: boto generate <schema|model|endpoint|operation|repository|migration|view|component|storage|oidc-login> <project> <name> [args] [--skip-tests] [--force]

Generate a schema, model, endpoint, operation, repository, migration, view, component or oidc-login with its test

Options:
  --skip-tests            Do not generate the test file
  --force                 Overwrite files that already exist
...
Endpoint actions (the last part of the name; verb and path follow from it):
  index   GET     /products
  show    GET     /products/:id
  create  POST    /products
  update  PATCH   /products/:id
  destroy DELETE  /products/:id
  search  QUERY   /products/search
...
```

A última parte do nome do endpoint é a ação: `index`, `show`, `create` e assim por diante. Ela decide o verbo e a rota.

## Passo 2: gerar o endpoint com o nome errado

Tente gerar o endpoint de listagem com `products index`, separado por espaço:

```bash
bin/boto g endpoint sales products index
```

```text
boto: Usage: boto generate endpoint <project> <name> [<verb> <path>] [param:type ...] [--body NAME] [--returns NAME] [--no-body] [--no-returns]
```

O comando falha com exit 1. O nome do endpoint é um só argumento, com a barra: `products/index`.

## Passo 3: gerar os três endpoints

```bash
bin/boto g endpoint sales products/index
```

```text
create apps/sales/src/endpoints/products/index.rb
create apps/sales/test/endpoints/products/index_test.rb
skip --returns [product] (no src/schemas/product_schema.rb)
endpoint GET /products
```

```bash
bin/boto g endpoint sales products/show
```

```text
create apps/sales/src/endpoints/products/show.rb
create apps/sales/test/endpoints/products/show_test.rb
skip --returns product (no src/schemas/product_schema.rb)
endpoint GET /products/:id
```

```bash
bin/boto g endpoint sales products/create
```

```text
create apps/sales/src/endpoints/products/create.rb
create apps/sales/test/endpoints/products/create_test.rb
skip --body product_input (no src/schemas/product_input_schema.rb)
skip --returns product (no src/schemas/product_schema.rb)
endpoint POST /products
```

Os avisos `skip` aparecem porque os schemas ainda não existem. O gerador só liga o `returns` e o `body` a schemas que já estão em `src/schemas/`. O passo 5 cria esses schemas, e o passo 6 gera os endpoints de novo com eles.

O endpoint gerado fica assim, com o `raise` no lugar do corpo:

```ruby
# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  post "/products"

  def call
    raise NotImplementedError, "Sales::Products::Create#call"
  end
end
```
{: data-file="apps/sales/src/endpoints/products/create.rb" }

## Passo 4: rodar os testes gerados

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 6466

# Running:

......NotImplementedError: Sales::Products::Show#call
...
12 runs, 13 assertions, 3 failures, 0 errors, 0 skips
1 project tested, 1 failed
failed: sales
```

Os testes gerados chamam o endpoint, que ainda não tem corpo, então o `NotImplementedError` aparece. É o estado esperado antes de escrever a lógica.

## Passo 5: criar os schemas

Os schemas descrevem o que entra e o que sai. O de entrada não tem `id`: quem cria o produto não o informa. O de saída inclui o `id`, que o banco gera:

```bash
bin/boto g schema sales product_input "name:string{120}" "price:decimal{10,2}"
```

```text
create apps/sales/src/schemas/product_input_schema.rb
create apps/sales/test/schemas/product_input_schema_test.rb
```

```bash
bin/boto g schema sales product "id:integer" "name:string{120}" "price:decimal{10,2}"
```

```text
create apps/sales/src/schemas/product_schema.rb
create apps/sales/test/schemas/product_schema_test.rb
```

```ruby
# frozen_string_literal: true

class Sales::ProductInputSchema < Boto::Schema
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
```
{: data-file="apps/sales/src/schemas/product_input_schema.rb" }

```ruby
# frozen_string_literal: true

class Sales::ProductSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
```
{: data-file="apps/sales/src/schemas/product_schema.rb" }

## Passo 6: gerar os endpoints de novo

Com os schemas prontos, rode o gerador de novo com `--force`. Ele sobrescreve os arquivos de endpoint, que ainda estão no esqueleto:

```bash
bin/boto g endpoint sales products/index --force
```

```text
create apps/sales/src/endpoints/products/index.rb
create apps/sales/test/endpoints/products/index_test.rb
endpoint GET /products  returns: [product]
```

```bash
bin/boto g endpoint sales products/show --force
```

```text
create apps/sales/src/endpoints/products/show.rb
create apps/sales/test/endpoints/products/show_test.rb
endpoint GET /products/:id  returns: product
```

```bash
bin/boto g endpoint sales products/create --force
```

```text
create apps/sales/src/endpoints/products/create.rb
create apps/sales/test/endpoints/products/create_test.rb
endpoint POST /products  body: product_input  returns: product
```

Se você gerar os schemas antes dos endpoints, não precisa do `--force`: o gerador já liga o `body` e o `returns` na primeira vez. O tutorial seguiu a ordem acima de propósito, para mostrar os `skip`.

O `--force` sobrescreve o arquivo inteiro. Por isso ele vem aqui, antes de você escrever os corpos: depois de escrever um corpo, rode o gerador com `--force` só se quiser apagá-lo.
{: .note }

## Passo 7: escrever o corpo dos endpoints

O gerador deixa o `NotImplementedError` no lugar da lógica. Você escreve o corpo à mão. Os três ficam assim.

Mostrar um produto, com `find` e `not_found` quando ele não existe:

```ruby
# frozen_string_literal: true

class Sales::Products::Show < Boto::Endpoint
  repository :product_repository
  get "/products/:id"
  param :id, Integer
  returns Sales::ProductSchema

  def call(id:)
    product_repository.find(id) or not_found
  end
end
```
{: data-file="apps/sales/src/endpoints/products/show.rb" }

Criar um produto, com o `body` já validado pelo schema de entrada:

```ruby
# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  repository :product_repository
  post "/products"
  body Sales::ProductInputSchema
  returns Sales::ProductSchema

  def call(body:)
    product_repository.create(**body.to_h)
  end
end
```
{: data-file="apps/sales/src/endpoints/products/create.rb" }

Listar os produtos:

```ruby
# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  repository :product_repository
  get "/products"
  returns [Sales::ProductSchema]

  def call
    product_repository.all
  end
end
```
{: data-file="apps/sales/src/endpoints/products/index.rb" }

`repository :product_repository` dá ao endpoint um método privado `product_repository`, que acha o `Sales::ProductRepository` pelo nome. Um nome que não casa com nenhum repository para o boot.

O `call` recebe os params como keyword args: `id:` no `show`, `body:` no `create`. Quem valida a entrada é o Boto, antes do `call`: um `id` que não é inteiro ou um `body` sem `name` nunca chega à sua lógica.

Os testes gerados também precisam de corpo. O de criação, por exemplo, fica em `apps/sales/test/endpoints/products/create_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::Products::CreateTest < Minitest::Test
  def test_post_products
    Sales::ProductRepository.test_transaction do
      input = %({"name":"Camiseta","price":"49.90"})

      response = Rack::MockRequest.new(APP).post("/products",
                                                 input:,
                                                 "CONTENT_TYPE" => "application/json",
                                                 "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_equal "Camiseta", JSON.parse(response.body)["name"]
    end
  end

  def test_post_invalid_product_is422
    response = Rack::MockRequest.new(APP).post("/products",
                                               input: %({"price":"abc"}),
                                               "CONTENT_TYPE" => "application/json",
                                               "HTTP_AUTHORIZATION" => "Bearer test-token")

    assert_equal 422, response.status
  end
end
```
{: data-file="apps/sales/test/endpoints/products/create_test.rb" }

Os testes de schema conferem o schema sozinho, sem HTTP: o `coerce` transforma a entrada no objeto do schema, ou levanta `Boto::Types::Invalid`. O schema de entrada, em `apps/sales/test/schemas/product_input_schema_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::ProductInputSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    input = Sales::ProductInputSchema.coerce("name" => "Caneca", "price" => "19.90")

    assert_equal "Caneca", input.name
    assert_equal BigDecimal("19.90"), input.price
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::ProductInputSchema.coerce("price" => "abc") }
  end
end
```
{: data-file="apps/sales/test/schemas/product_input_schema_test.rb" }

E o de saída, em `apps/sales/test/schemas/product_schema_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::ProductSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    product = Sales::ProductSchema.coerce("id" => 1, "name" => "Caneca", "price" => "19.90")

    assert_equal 1, product.id
    assert_equal "Caneca", product.name
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::ProductSchema.coerce("id" => "abc", "name" => "Caneca", "price" => "19.90") }
  end
end
```
{: data-file="apps/sales/test/schemas/product_schema_test.rb" }

Os outros testes de endpoint (`index` e `show`) seguem o mesmo padrão. Troque o `flunk` de cada um por uma asserção desse tipo.

## Passo 8: subir a solution e chamar a API

A partir daqui os `curl` levam um token. O template `webapi` já liga o `:auth`, e no ambiente de desenvolvimento o token fixo é `dev-token`. Ele está em `config/environments/development/plugins.rb`, que veio com o projeto no capítulo 3:

```ruby
# frozen_string_literal: true

# Development: a fixed token keeps boto run working without API_TOKENS.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, tokens: %w[dev-token]
end
```
{: data-file="apps/sales/config/environments/development/plugins.rb" }

Sem o header `Authorization: Bearer dev-token`, as rotas respondem 401. Todos os `curl` deste capítulo levam esse header, por isso são mais longos que os do capítulo 3.
{: .note }

Em um terminal, dentro de `store/`, suba a solution:

```bash
bin/dev
```

No outro terminal, crie um produto:

```bash
curl -s -i --retry 30 --retry-connrefused --retry-delay 1 -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"name":"Caneca","price":"19.90"}' 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
...

{"id":1,"name":"Caneca","price":"19.9"}
```

Crie um segundo produto:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"name":"Camiseta","price":"49.90"}' 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
...

{"id":2,"name":"Camiseta","price":"49.9"}
```

Liste os produtos:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
...

[{"id":1,"name":"Caneca","price":"19.9"},{"id":2,"name":"Camiseta","price":"49.9"}]
```

Busque um produto pelo id:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 200 OK
...

{"id":1,"name":"Caneca","price":"19.9"}
```

Um id que não existe devolve 404, e o corpo vem do `not_found` do `show`:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/99
```

```text
HTTP/1.1 404 Not Found
...

{"type":"about:blank","title":"Not Found","status":404}
```

Um corpo que não passa no schema de entrada devolve 422, com a lista de erros por campo. O preço `abc` não é decimal, e o `name` está faltando:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"price":"abc"}' 127.0.0.1:3000/products
```

```text
HTTP/1.1 422 Unprocessable Content
...

{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"param":"name","message":"is required"},{"param":"price","message":"must be a decimal"}]}
```

Um id que não é inteiro também devolve 422, porque o `param :id, Integer` falha antes do `call`:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/abc
```

```text
HTTP/1.1 422 Unprocessable Content
...

{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"param":"id","message":"must be an Integer"}]}
```

Os cabeçalhos foram omitidos com `...` para caber na página. Repare que o preço volta como `"19.9"`, como o schema de saída o devolve.
{: .note }

No terminal do `bin/dev`, aperte `Ctrl-C` para parar.

## Passo 9: rodar os testes e o check

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 27863

# Running:

..................

Finished in 0.011561s, 1556.9587 runs/s, 2162.4427 assertions/s.

18 runs, 25 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

```bash
bin/boto test catalog
```

```text
== catalog
Run options: --seed 4649

# Running:

.....

Finished in 0.001427s, 3503.8543 runs/s, 3503.8543 assertions/s.

5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

```bash
bin/boto check
```

```text
No isolation violations in 2 projects
```

**O que aconteceu.** O gerador criou o esqueleto do endpoint, o schema validou a entrada e a saída, e o `call` ficou só com a lógica. Os erros 404 e 422 vieram do Boto, sem código seu. Veja [Endpoints]({{ '/guide/endpoints/' | relative_url }}) e [Schemas]({{ '/guide/schemas/' | relative_url }}).
{: .note }

**Próximo capítulo:** [Regras de negócio]({{ '/getting-started/business-rules/' | relative_url }}).
