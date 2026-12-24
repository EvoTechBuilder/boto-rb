---
title: Testes
parent: Guia
lang: pt-BR
permalink: /guide/testing/
nav_order: 20
---

# Testes

Os testes ficam dentro de cada projeto, com [Minitest](https://github.com/minitest/minitest), e o `boto test` roda todos.

```bash
boto test               # todos os projetos
boto test pedidos       # um projeto
boto test --affected    # só os projetos afetados desde a main
```

## Endpoint testado chamando `call` direto

Um endpoint é testado chamando `call` direto, sem servidor:

```ruby
require "test_helper"

class Pedidos::Users::ShowTest < Minitest::Test
  def test_returns_the_user
    assert_equal "Ana", Pedidos::Users::Show.new.call(id: 1)[:name]
  end
end
```
{: data-file="apps/pedidos/test/endpoints/users/show_test.rb" }

## Endpoint WebSocket

`Boto::WebSocket::TestSocket` roda o bloco do `connect` sem servidor. `receives:` são as mensagens do cliente, em ordem; depois da última, o cliente sai:

```ruby
class Chat::Rooms::LiveTest < Minitest::Test
  def test_refuses_an_invalid_message
    socket = Boto::WebSocket::TestSocket.new(Chat::Rooms::Live, receives: [[:message, { text: "x" * 30 }]])

    socket.run(Chat::Rooms::Live.new.call(id: 7))

    assert_empty socket.sent
    assert_equal "message", socket.errors.first["event"]
  end
end
```
{: data-file="apps/chat/test/endpoints/rooms/live_test.rb" }

`sent` tem os eventos que o socket mandou (`[[:message, { "text" => "hi" }]]`), `errors` as mensagens recusadas `reason` por que a conexão acabou e `close_code` o código que o cliente recebeu (`1001` depois de `socket.close(reconnect: true)`). Um erro levantado no bloco chega ao teste. O `relay` entrega só o que a inscrição já tem.

## Pilha completa

Para testar a pilha completa (roteamento, params e plugins), o `test_helper.rb` gerado expõe o app do projeto como `APP`, para usar com `Rack::MockRequest`:

```ruby
response = Rack::MockRequest.new(APP).get("/users/1", "HTTP_AUTHORIZATION" => "Bearer test-token")
assert_equal 200, response.status
```

## Jobs nos testes

No ambiente `test`, o `perform_later` só enfileira. Inclua o `Boto::Job::Testing` para olhar a fila (`enqueued_jobs`), rodá-la (`run_jobs`) e enfileirar a execução de um horário (`travel_schedule`). Veja [Jobs]({{ '/guide/jobs/' | relative_url }}).

## Arquivos nos testes

O serviço `test` do `config/storage.yml` grava em `tmp/storage`, que o git ignora, e nenhum teste precisa de rede. `Boto::Storage.for` devolve o serviço de storage padrão do projeto carregado, ou um serviço nomeado com um segundo argumento:

```ruby
file = Rack::Multipart::UploadedFile.new("test/fixtures/foto.png", "image/png")
response = Rack::MockRequest.new(APP).post("/products/1/images", params: { image: file })
attachment = Boto::Attachment.from_h(JSON.parse(response.body).fetch("attachment"))
assert Boto::Storage.for(:catalogo).exist?(attachment)
```

Para não usar disco nos testes, aponte o serviço `test` para `service: Memory`, cujas URLs são `memory://<key>`. O [guia de upload de arquivos]({{ '/guide/uploads/' | relative_url }}) mostra o endpoint.
