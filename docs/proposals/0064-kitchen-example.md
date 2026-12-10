# 0064: exemplo `kitchen`, a boto-rb-web completa

Status: aprovada

## Problema

O único exemplo com a boto-rb-web é o `storefront` do `store`, que é o do
tutorial: duas páginas, um componente, `state` e `action`. Nenhum exemplo
mostra o resto da gem (proposta 0050 e 0058):

- `subscribe` ao vivo com `:pubsub`;
- `source` e `call_endpoint`;
- `computed`, `emit`, `client def` e o `event` da ação;
- os comandos do `browser`;
- `state` com `store: :local | :session | :cookie`;
- Tailwind;
- login com sessão e CSRF.

Quem quer escrever um projeto `web` de verdade não tem onde ver essas peças
juntas, nem como elas se encaixam com autenticação e papéis. O taskboard e o
helpdesk mostram o frontend com spa; falta o caminho sem Node.

## API pública

Nada muda nas gems. O exemplo é uma solution em `examples/kitchen`, no mesmo
molde dos outros da proposta 0056: `bin/setup`, contas demo, `GET /demo`,
`script/smoke`, um job na CI e o README com os acessos.

### O domínio

Um restaurante. O salão (garçom) monta o pedido de uma mesa e acompanha o
preparo; a cozinha (cozinheiro) vê a fila ao vivo e avança cada pedido
(recebido, preparando, pronto, entregue).

```ruby
# Botofile
solution "kitchen"

project "menu",    template: :library
project "kitchen", template: :web, refs: %w[menu]
```

- `menu` (library): pratos, estações (chapa, fria, bebidas), tempo de preparo
  e as regras puras: total do pedido em `decimal{8,2}`, a transição de status
  permitida (só para a frente, e só o cozinheiro).
- `kitchen` (web, `--css tailwind`): as tabelas (pratos, pedidos, itens,
  usuários), os endpoints, as views e os componentes.

### As páginas e o que cada uma mostra

| Página | Quem | Peças da boto-rb-web |
|---|---|---|
| `GET /login` | todos | formulário com `:csrf`; quadro "Acesso de demonstração" (do `GET /demo`) com o botão que preenche o login |
| `GET /orders/new` | garçom | `state :draft, ..., store: :session` (o rascunho sobrevive ao reload); `computed def total`; o componente `kitchen-dish-picker` (só apresentação, `input` e `emit :added`); a ação `place` com `call_endpoint Kitchen::Orders::Create`, o 422 mostrado sem sair da tela e `browser.focus("#table")`; no sucesso, `browser.navigate("/orders/#{id}")` |
| `GET /orders/:id` | garçom | o pedido com `subscribe { "order:#{id}" }` (o status muda ao vivo); `browser.copy(code)` no código do pedido |
| `GET /board` | cozinheiro | a fila com `subscribe { "orders" }`; um `kitchen-order-card` por pedido, com `source Kitchen::Orders::Show, id: :order_id` e `subscribe { "order:#{order_id}" }`; a ação `advance(event)` lê o `event.target.data[:status]` e chama `call_endpoint Kitchen::Orders::Advance`; o card avisa o quadro com `emit :advanced`; o filtro de estação em `state :station, String, store: :local` |
| layout | todos | `kitchen-current-user` com `source Kitchen::Me::Show` (o papel 3 da 0058); `kitchen-theme` com `state :theme, String, store: :cookie` (a página nunca pisca o tema errado) |

O tempo de espera de cada card é um helper com `client def`, para o
navegador contar os minutos sem ir ao servidor:

```ruby
# apps/kitchen/src/helpers/clock.rb
module Kitchen::Helpers::Clock
  extend Boto::Helper

  client def waiting(seconds) = "#{seconds / 60} min"
end
```

### Login, sessão e papéis

O template `web` já liga `:sessions` e `:csrf`. O login (`POST /login`)
confere a senha com `Boto::Security::Password` e guarda o id do usuário na
sessão. A estratégia do `:auth` é uma subclasse do esquema base, que recebe
o env inteiro:

```ruby
# apps/kitchen/src/middlewares/auth/session_user.rb
class Kitchen::Middlewares::Auth::SessionUser < Boto::Authentication
  def authenticate(env)
    id = env["rack.session"]&.[]("user_id") or return
    user = Kitchen::UserRepository.find(id) or return
    { user_id: user.id, role: user.role }.freeze
  end
end
```

Sem sessão, o principal é `nil` e o endpoint responde 401; a view mostra a
página de erro, e o login e o `GET /demo` fazem `skip :auth`. Os endpoints
usam `authorize` pelo papel: só o garçom cria pedido, só o cozinheiro
avança. O `:sessions` guarda a
sessão em `env["rack.session"]`.

### Ao vivo

A operation que cria ou avança um pedido publica em `orders` e em
`order:<id>` (`publish` depois do commit). `:pubsub` em memória em
development; em produção, `Boto::Redis::PubSubStore` no
`config/environments/production/plugins.rb`, porque o `boto deploy` sobe um
processo por núcleo.

### Demonstração e monitor

- Contas demo fixas e públicas, só com `BOTO_DEMO=1`: o garçom
  `waiter@kitchen.example` e o cozinheiro `cook@kitchen.example`, com a
  senha `demo-password-2026`. Não trocam a senha. O seed traz o cardápio.
- `:telemetry` com o management-ui: cada página e cada ação têm série
  própria no painel (proposta 0053), o que o exemplo mostra no README.
- O logo do Boto no cabeçalho e no ícone da aba, como os outros (0056).

## Estrutura

```
examples/kitchen/
├── Botofile, Gemfile, Gemfile.projects, Gemfile.lock, .gitignore
├── bin/                     # setup (segredos, migrate, seed), dev, boto
├── README.md
├── script/smoke
├── libs/menu/src/{models,operations}/ e test/
└── apps/kitchen/
    ├── Gemfile              # boto-rb-web, -security, -data, -telemetry, -redis, sqlite3, tailwindcss-ruby
    ├── config/              # app.rb, plugins.rb, environments/production/plugins.rb, database.yml
    ├── db/migrations/
    ├── src/
    │   ├── endpoints/       # login, logout, demo, me, orders (new, show, create, advance), board
    │   ├── middlewares/auth/session_user.rb
    │   ├── operations/      # orders: place, advance (publicam)
    │   ├── repositories/, models/, schemas/
    │   ├── views/           # login, orders/new, orders/show, board/index, _layouts, _components
    │   ├── components/      # dish_picker, order_card, current_user, theme
    │   ├── helpers/clock.rb
    │   └── assets/          # application.css (Tailwind), logo
    └── test/                # views com View.build, componentes com Boto::Component.render, ações chamadas direto
```

Também: a linha do `kitchen` em `examples/README.md`, o link no guia de
views (`site/guide/views.md`, nas duas línguas) e o job em
`.github/workflows/examples.yml`.

## Fase do roadmap

2.x, junto com os exemplos da proposta 0056. Entra como mais um ramo do
plano dos exemplos, independente do helpdesk: só toca `examples/kitchen/`
(e, no fim, o README dos exemplos, o site e o workflow).

## Performance

Nada muda nas gems. No exemplo, os templates compilam no boot, como em todo
projeto `web`; o `:pubsub` em memória atende o development.

## Segurança

- **Sessão e CSRF:** o cookie do `:sessions` é cifrado com a
  `BOTO_SECRET_KEY`, que o `bin/setup` gera no `.env.development.local`
  (0600, fora do git); as ações passam pelo `:csrf`.
- **Papéis no endpoint, nunca na view:** a view só chama endpoints
  (`call_endpoint`, `source`), que conferem `:auth` e `authorize`; o
  `boto check` (`view_layer`) garante que nenhuma view toca operation ou
  repository.
- **Entrada do navegador:** `event`, `store: :local/:session/:cookie` são
  entrada não confiável; a ação converte o que usa e o endpoint confere de
  novo.
- **Contas demo públicas de propósito**, só com `BOTO_DEMO=1`, sem troca de
  senha, como na 0056. Nenhum segredo real no git.

## Compatibilidade

Sem mudança nas gems nem em semver. CHANGELOG: a linha dos exemplos em
`Added` ganha o `kitchen`.

## Testes planejados

- `menu`: total com decimal, transições permitidas e proibidas, sem banco.
- `kitchen`:
  - endpoints: login (senha errada, e-mail inexistente com hash de tempo
    constante), `authorize` por papel (garçom não avança, cozinheiro não cria),
    `GET /demo` com e sem `BOTO_DEMO`;
  - operations: criar e avançar publicam nos canais certos
    (`Repository.test_transaction`, proposta 0061);
  - views e componentes: `View.build(valor)` e `Boto::Component.render`; as
    ações chamadas direto (o 422 do `place` vira mensagem, o sucesso manda o
    `navigate`; o `advance` lê o `event` e emite `advanced`); o `source` do
    card; os estados com `store:`.
- `bin/boto check` sem aviso de `view_layer` nem de Tailwind montado com ERB.
- `script/smoke`: login demo dos dois papéis com o token CSRF, as páginas
  respondem HTML, o stream `GET /_boto/web/events` abre para o quadro, e o
  painel do management-ui mostra a série de uma página.

## Alternativas descartadas

- **Crescer o `storefront` do `store`:** o store é o tutorial, e precisa
  continuar pequeno.
- **Testes ponta a ponta com Playwright no exemplo:** a gem já tem os
  dela; no exemplo, o smoke com curl basta e não pede Node na CI.
- **Pôr tudo numa página só:** cada página mostra um papel de componente;
  juntas, ficariam difíceis de ler.
- **Login por JWT como no taskboard:** num projeto `web` o caminho natural é
  a sessão com CSRF, e é o que falta mostrar.
