---
title: Testes, segurança e avisos
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/checks/
nav_order: 8
---

# Testes, segurança e avisos

Como testar uma página, o que o framework protege e o que o `boto check` aponta.

## Testes

Endpoints são testados chamando `call` direto, como o teste que o `boto g view` gera para o endpoint:

```ruby
value = Painel::Home::Index.new.call
```

Uma view é testada com `build`, que recebe o valor que o endpoint devolve e roda o `mount`. `Boto::Component.render` devolve o HTML do template, como a página o renderiza, sem app nem servidor. Este é o teste que o template `web` gera:

```ruby
# frozen_string_literal: true

require "test_helper"

class PainelHomeViewTest < Minitest::Test
  def test_mount_takes_the_count_and_renders_it
    view = Painel::Views::Home::Index.build({ count: 3 })

    assert_equal 3, view.count
    assert_includes Boto::Component.render(view), "Count: 3"
  end
end
```
{: data-file="apps/painel/test/views/home/index_test.rb" }

As ações são métodos comuns e podem ser chamadas direto na view montada:

```ruby
view = Painel::Views::Home::Index.build({ count: 0 })
view.bump(by: 2)
assert_includes Boto::Component.render(view), "Count: 2"
```

- **`call_endpoint` e `reload`** precisam de um invoker de endpoints. Passe `invoker:` para `build`: um objeto que responde a `call(endpoint, **params)` com o retorno serializado, ou levanta um `Boto::Error`. Os testes da própria view (`test/boto/view_test.rb` no `boto-rb-web`) usam um dublê desse tipo.
- **Cookies e comandos do `browser`** precisam do request: num teste montado sem request, `set_cookie` levanta erro, e os comandos do `browser` são recusados fora de uma ação. Teste-os pela pilha Rack, como abaixo.
- **Um componente com `source`** também é montado com `invoker:`, e o `mount` dele recebe o retorno desse invoker.
- **Uma página é testada pela pilha Rack,** com o endpoint e a view juntos:

```ruby
# frozen_string_literal: true

require "test_helper"

class PainelHomeTest < Minitest::Test
  def test_home_renders_the_counter_at_zero
    response = Rack::MockRequest.new(APP).get("/", "HTTP_HOST" => "example.org")

    assert_equal 200, response.status
    assert_includes response.body, "Count: 0"
    assert_includes response.body, "<!DOCTYPE html>"
  end
end
```
{: data-file="apps/painel/test/endpoints/home/index_test.rb" }

`boto g view` e `boto g component` geram os testes deles com um `flunk` de propósito: eles falham até você escrever a asserção. `--skip-tests` não gera os arquivos.

## Segurança

- **Endpoint primeiro:** toda alteração de dados passa por um endpoint, com o `:auth`, o `authorize` e o `rate_limit` dele, inclusive as que partem de uma ação de uma view. Uma view não tem como alcançar um repository ou uma operation.
- **Tempo real sem vazamento:** o evento publicado não entra na view. A view roda o endpoint dela de novo, com o `:auth` e o `authorize`. Assinar o canal de outro cliente só revela que algo mudou, nunca o dado; um nome de canal com um id que o cliente não adivinha esconde até isso.
- **`source` de componente:** roda com o principal do request e os plugins do endpoint, como o `call_endpoint`.
- **Snapshot assinado:** cada página e cada resposta de ação carrega um snapshot assinado com HMAC-SHA256. Ele guarda a classe, os params, os states `readonly` e o caminho dos componentes. Um snapshot adulterado recebe um `400` e nada roda.
- **Validade:** o snapshot expira em 12 horas por padrão. Cada resposta traz um snapshot novo, então uma página em uso nunca expira. Um snapshot vencido recebe um `400` com o motivo `expired`: o runtime busca a página de novo e repete a ação uma vez. Se falhar de novo, o erro aparece como o de qualquer ação. O prazo é configurável com `app.web snapshot_ttl:` (veja [Configuração]({{ '/reference/configuration/' | relative_url }})).
- **Chave:** a chave vem de `BOTO_SECRET_KEY` (veja [Variáveis de ambiente]({{ '/reference/environment/' | relative_url }})). Fora de `development`, o projeto não sobe sem ela, e `boto deploy` recusa um projeto web sem a chave. Em `development`, `boto run` gera uma e a grava no `.env.development.local` do projeto, que fica fora do git, então reiniciar o servidor não invalida as páginas abertas. Cada uso (snapshot, sessions) tem a própria subchave, derivada com HKDF.
- **O state fica visível:** ele vai para o navegador, e o mesmo vale para um `store:`. Um valor em `:local`, `:session` ou `:cookie` é texto puro no navegador. Nunca guarde um segredo num `state`. `boto check` avisa sobre states com nomes como `password`, `token` e `secret`.
- **Cookies de um state `store: :cookie`** são legíveis pelos scripts do navegador (não são `HttpOnly`). Use-os só para apresentação, como o tema.
- **Sessão num state:** o que uma página copia de `request.session` ou de um cookie `http_only` para um `state` fica visível no navegador. Guarde na `request.session`, que é criptografada. O cookie do `:sessions` é recusado por `set_cookie` e `delete_cookie`.
- **Entrada do navegador:** states alterados pelo cliente, argumentos de ação (`arg`), o `event` de uma ação e props de filhos são coagidos pelos tipos, com um `422` quando inválidos. Nada neles decide permissão: o endpoint chamado por `call_endpoint` confere de novo. `readonly` só muda no servidor, e só `action def` pode ser chamado.
- **Open redirect:** `browser.navigate` e `browser.replace` aceitam só caminhos do mesmo site.
- **Plugins:** `:sessions` guarda a sessão num cookie assinado e criptografado, `:csrf` exige o token em cada ação, e `:secure_headers` põe os headers de segurança. Os três estão em [Plugins]({{ '/reference/plugins/' | relative_url }}). `:csrf` cobre as ações da view, que passam pela pilha própria da view.

## Avisos do `boto check`

`boto check` falha, com status de saída `1`, numa view ou componente que alcança uma operation, um repository ou um model (veja [A regra é conferida]({{ '/gems/web/project/' | relative_url }}#a-regra-é-conferida)), e num layout que pede ao `asset_path` um nome que o `src/assets/` não serve, com arquivo e linha. Ele também aponta, sem falhar, estes casos:

- uma view cujo endpoint não tem rota (a página nunca é alcançada);
- uma view sem o endpoint espelhado ao lado dela em `endpoints/`;
- um template em `views/` que nenhuma página renderiza;
- uma leitura que cai no servidor, com arquivo e linha;
- um `client def` fora do subconjunto;
- uma classe do Tailwind montada por interpolação;
- um state com o nome de um segredo;
- um atributo na tag de um componente que não é uma prop dele, com arquivo e linha;
- uma view ou um componente que usa `subscribe` num projeto sem `:pubsub`;
- um arquivo no primeiro nível de `src/assets/` que não é servido (veja [Imagens e fontes]({{ '/gems/web/styles/' | relative_url }}#imagens-e-fontes)).

## Telemetria

Com `plugin.use :telemetry` em `config/plugins.rb` (e a gem `boto-rb-telemetry` no Gemfile do projeto), o monitor da management UI mostra uma linha por página e uma por ação, refresh, bloco e mount, no formato `POST /_boto/web/<classe>#<nome>`, e a aba Serviços lista as páginas com o selo `page`. O template não liga o plugin. Veja [Telemetria]({{ '/guide/telemetry/' | relative_url }}).
