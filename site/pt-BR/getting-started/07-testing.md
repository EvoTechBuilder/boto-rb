---
title: Testes
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/testing/
nav_order: 7
---

# Testes

Neste capítulo você roda os testes do projeto com `boto test`, lê as opções do comando e escreve um teste que chama o endpoint direto, com `call`, sem servidor e sem a pilha Rack. Ele é o caminho mais rápido para testar a lógica de um endpoint.

## Passo 1: ver as opções do comando

```bash
bin/boto help test
```

```text
Usage: boto test [project] [--affected] [--base REF]

Run the tests of the solution's projects

Options:
  --affected   Only projects affected by changes since the base ref
  --base REF   Git ref to compare with (default main)
```

Sem argumento, `boto test` roda os testes de todos os projetos. Com um nome, só os daquele projeto. Com `--affected`, só os projetos mudados desde o `--base` (o padrão é `main`).

## Passo 2: rodar os testes atuais

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 22051

# Running:

............................

Finished in 0.007064s, 3963.7599 runs/s, 5662.5142 assertions/s.

28 runs, 40 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

Os 28 testes são os que você escreveu nos capítulos anteriores, e todos passam. O `--seed` muda a ordem em que os testes rodam, e a cada execução ele é outro.

## Passo 3: testar o endpoint chamando `call`

Os testes de endpoint do capítulo 5 usam `Rack::MockRequest`, que passa pela pilha inteira de plugins. Para testar só a lógica, você chama o `call` direto, com os params como keyword args. O arquivo `apps/sales/test/endpoints/products/show_call_test.rb` faz isso para o `show`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::Products::ShowCallTest < Minitest::Test
  def test_call_returns_the_product
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      assert_equal "Caneca", Sales::Products::Show.new.call(id: product.id).name
    end
  end

  def test_call_raises_not_found_for_a_missing_product
    assert_raises(Boto::Error::NotFound) { Sales::Products::Show.new.call(id: 999_999) }
  end
end
```
{: data-file="apps/sales/test/endpoints/products/show_call_test.rb" }

O primeiro teste confere o retorno. O segundo confere que um id inexistente levanta `Boto::Error::NotFound`: quem converte essa exceção em 404 é o Boto, na fronteira HTTP. O teste de `call` não precisa passar por ela para provar a regra.

Use `call` para a lógica de um endpoint e `Rack::MockRequest` quando o que você quer provar é a resposta HTTP: status, cabeçalhos e corpo. Os dois tipos de teste se completam.
{: .note }

## Passo 4: rodar os testes de novo

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 42699

# Running:

..............................

Finished in 0.013789s, 2175.6473 runs/s, 3045.9062 assertions/s.

30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

Os dois testes novos entraram: são 30 runs agora.

## Passo 5: rodar todos os projetos, com e sem YJIT

```bash
bin/boto test
```

```text
== catalog
Run options: --seed 63757

# Running:

.....

5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
Run options: --seed 42428

# Running:

..............................

Finished in 0.013440s, 2232.1429 runs/s, 3125.0000 assertions/s.

30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

```bash
RUBY_YJIT_ENABLE=1 bin/boto test
```

```text
== catalog
...
5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
...
30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

```bash
env -u RUBY_YJIT_ENABLE bin/boto test
```

```text
== catalog
...
5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
...
30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

A suíte passa nos dois modos. Vale rodar os dois antes de subir uma mudança.

**O que aconteceu.** Cada projeto tem a pasta `test/` espelhando o código, e o `boto test` roda todas elas. Um teste pode chamar o endpoint direto (com `call`) ou pela pilha Rack (com `Rack::MockRequest`). Veja [Testes]({{ '/guide/testing/' | relative_url }}).
{: .note }

**Próximo capítulo:** [Protegendo a API]({{ '/getting-started/securing-the-api/' | relative_url }}).
