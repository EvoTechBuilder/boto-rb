# 0054: remover as depreciações marcadas para a 1.0

## Problema

Cinco formas antigas ainda funcionam, mas mostram aviso, e três propostas
prometeram tirá-las na 1.0. Enquanto elas existem, o core e o CLI carregam
código só de compatibilidade:

| Forma antiga | Substituta | Proposta | Onde vive hoje |
|---|---|---|---|
| `app.use :plugin` no `config/app.rb` | `Boto::Plugin.configure` no `config/plugins.rb` | 0034 | `Configuration#use`, `@legacy_use`, `Boot#warn_legacy_formats` |
| `config/environments/<env>.rb` (um arquivo) | `config/environments/<env>/app.rb` e `plugins.rb` | 0034 | `Configuration::LEGACY_ENVIRONMENT_PHASE` |
| `Pedidos::RequestId` (middleware fora de `Middlewares`) | `Pedidos::Middlewares::RequestId` | 0039 | `Boto::LegacyMiddlewareAliases` (`const_missing` no namespace do projeto) |
| `Boto::Plugins::Auth::Bearer` (e `Basic`, `ApiKey`, `Jwt`, `Signature`) | `Boto::Authentication::Bearer` | 0039 | `Boto::Plugins::Auth.const_missing` |
| `plugin.use :database, url:` | `config/database.yml` | 0025 | `Database#configure_url` |

Junto com elas saem os avisos do `boto check` que só existem para a migração:

- **`Warnings::LegacyPluginConfig`**: avisa sobre `app.use`, sobre o arquivo
  único por ambiente e sobre a ordem de plugins diferente da anterior à 0.26.
- **`Warnings::MiddlewareName`**: avisa sobre classes com o nome sem
  `Middlewares`.

A 0025 marcou o `url:` como depreciado, mas não disse quando ele sai. Ele
entra aqui para a 1.0 não começar com uma depreciação pendente (veja as
questões em aberto).

## API pública

Nada muda para quem já migrou. Quem não migrou passa a ter um erro no boot,
com a correção na mensagem. Silêncio seria pior: uma configuração ignorada
sem aviso deixaria de ligar um plugin de segurança.

```
$ boto run
project "pedidos": app.use was removed in 1.0 (config/app.rb:4)
Fix: declare the plugin in config/plugins.rb with Boto::Plugin.configure { |plugin| plugin.use :cors, ... }
```

```
$ boto run
project "pedidos": config/environments/production.rb was removed in 1.0
Fix: move it to config/environments/production/app.rb (app settings) and config/environments/production/plugins.rb (plugins)
```

```ruby
# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :database, url: ENV["DATABASE_URL"]
  # => ArgumentError: database: url: was removed in 1.0; move it to config/database.yml (url: <%= ENV["DATABASE_URL"] %>)
end
```

### `config/database.yml` completo

Com o `url:` fora do `config/plugins.rb`, tudo da conexão passa a ficar no
`config/database.yml`. Hoje o arquivo aceita a `url` ou os campos separados,
nunca os dois juntos, e não tem as opções do PostgreSQL. Isso muda assim:

```yaml
# apps/pedidos/config/database.yml
production:
  url: <%= env.fetch("DATABASE_URL") %>   # opcional; os campos abaixo vencem a url
  host: db.interno
  port: 5432
  database: pedidos
  username: pedidos
  password: <%= env.fetch("DATABASE_PASSWORD") %>
  pool: 10
  pool_timeout: 5
  sslmode: verify-full
  sslrootcert: /etc/ssl/rds.pem
  connect_timeout: 5
  search_path: [pedidos, public]
  encoding: UTF8
  application_name: pedidos
  driver_options:                          # o resto do libpq, repassado sem conferir
    keepalives_idle: 30
```

- **`url` e campos juntos:** os campos completam e sobrescrevem a `url`. Por
  exemplo, a `url` vem sem a senha e a `password` vem de um segredo. É a
  regra do Sequel (`Sequel.connect(url, opts)`).
- **Chaves aceitas:**
  - `url`, `adapter`, `host`, `port`, `database`, `username`, `password`,
    `pool` e `pool_timeout`.
  - Do PostgreSQL: `sslmode`, `sslrootcert`, `connect_timeout`,
    `search_path`, `encoding` e `application_name`.
  - `driver_options`: um Hash repassado ao `pg` como está, para as opções do
    libpq que não estão na lista.
- **Chave desconhecida segue erro**, como hoje, para um erro de digitação
  não ser ignorado. A mensagem diz as chaves válidas.
- **`user` vira `username`**, o nome usado pelos outros frameworks. O `user`
  passa a ser uma chave desconhecida, com a dica do nome novo.
- **`adapter` só é exigido sem `url`.**
- **Nenhuma mensagem mostra valores**, só nomes de chave, como hoje. Uma
  senha não chega ao relatório do boot.

Nos dois casos de nome antigo, o Ruby já dá a resposta certa:

- **Middleware:** uma referência a `Pedidos::RequestId` vira `NameError`. Um
  arquivo em `middlewares/` que ainda define o nome antigo já falha no boot
  com o erro do loader, que mostra o arquivo e o nome novo
  (`MISNAMED_MIDDLEWARE_MESSAGE`). O texto "references keep working until
  1.0" sai dessa mensagem.
- **Auth:** `Boto::Plugins::Auth::Bearer` vira `NameError`
  (`uninitialized constant`).

O uso programático da `Configuration` (benchmarks, testes, quem monta um
`Boto::App` à mão) segue pelo `declare_plugin`, que já existe e é o que o
`Boto::Plugin.configure` chama.

## Estrutura

**`boto-rb` (core):**

- **`Configuration`**: sai a fase `LEGACY_ENVIRONMENT_PHASE`, junto com
  `legacy_use?`, `legacy_environment_file?` e `@legacy_use`. O `use`
  continua existindo só para levantar `Boto::Configuration::RemovedError`
  com o arquivo e a linha (`caller_locations`). Esse caminho só roda no boot
  de um projeto não migrado.
- **`Boot`**: sai o `warn_legacy_formats` e entra a checagem do arquivo
  `config/environments/<env>.rb`. Se ele existir, o boot levanta o mesmo
  `RemovedError`. É um `File.exist?` por projeto, no boot.
- **`Boto::LegacyMiddlewareAliases`**: o arquivo é apagado, e sai o `extend`
  no `ProjectLoader`. O `MISNAMED_MIDDLEWARE_FIX` perde a frase sobre o nome
  antigo.
- **`RemovedError`**: é uma subclasse de `Boto::App::BootError`, então o
  `Runner` do CLI já mostra a mensagem sem backtrace.

**`boto-rb-security`:** sai o `const_missing` de `Boto::Plugins::Auth`, junto
com `DEPRECATED_ALIASES` e o controle de avisos.

**`boto-rb-data`:**

- **`Plugins::Database`:** sai o `configure_url`, junto com
  `DEPRECATED_URL_MESSAGE`. O `url:` passa a levantar `ArgumentError` com a
  correção, e o `NO_SOURCE_MESSAGE` deixa de citar o `url:`.
- **`Database::ConnectionSettings`:** ganha as chaves novas e deixa de
  recusar a mistura de `url` com campos. O `target` passa a ser a `url` mais
  um Hash de opções. `Connections.open` recebe os dois e chama
  `Sequel.connect(url, opts)`, ou `Sequel.connect(opts)` sem a `url`.
- **`user` vira `username`.**
- **`boto db`** lê o mesmo `ConnectionSettings`, então não precisa de
  mudança própria.

**`boto-rb-cli`:**

- **Arquivos apagados:** `warnings/legacy_plugin_config.rb` e
  `warnings/middleware_name.rb`, com os testes deles.
- **`commands/check.rb`:** perde as chamadas desses dois avisos.
- **`gemfiles/gem_check.rb`:** perde o `LEGACY_CONFIG`. O plugin sem gem
  passa a apontar sempre para o `config/plugins.rb`.

**Testes que usam as formas antigas como fixture:** cerca de 40 arquivos
(core, CLI, data, security) passam para `config/plugins.rb`,
`config/database.yml` e os nomes novos. Os testes que provavam o aviso viram
testes do erro.

**Site:** saem as menções às formas antigas e aos avisos, nas duas línguas,
em `guide/plugins`, `guide/authentication`, `guide/database`,
`guide/running`, `reference/configuration` e `reference/plugins`. Entra uma
seção "Migrando para a 1.0" com a tabela acima.

## Fase do roadmap

Fase 4, antes do lançamento público. Esta é a parte mecânica do que falta
para a 1.0.

## Performance

- **Boot:** um `File.exist?` a mais por projeto e um `const_missing` a menos
  no namespace de cada projeto.
- **Por request:** nada muda. Os aliases só rodavam na resolução de
  constante, e os avisos só no boot.

## Segurança

- **Erro em vez de ignorar:** ignorar em silêncio o `config/environments/production.rb`
  ou um `app.use :auth` deixaria o projeto sem um plugin que o autor achava
  ligado. Por isso as formas removidas levantam erro.
- **Nenhum default muda.**

## Compatibilidade

É uma mudança que quebra compatibilidade. O CHANGELOG ganha uma seção
**Removed**, com uma linha por item da tabela. Os commits levam `!` e o
footer `BREAKING CHANGE`.

O semver permite quebrar numa minor antes da 1.0. As remoções podem sair numa
0.37 ou entrar direto na 1.0 (questão em aberto).

## Testes planejados

**Core:**

- `app.use` dentro do `config/app.rb` levanta `RemovedError` com o arquivo e
  a linha.
- `config/environments/production.rb` presente levanta `RemovedError` no
  boot. Sem ele, o boot segue igual.
- `Pedidos::RequestId` levanta `NameError`, e
  `Pedidos::Middlewares::RequestId` resolve.
- A mensagem do loader para middleware com nome errado não cita mais o alias.

**Gems:**

- **security:** `Boto::Plugins::Auth::Bearer` levanta `NameError`.
- **data:**
  - `url:` levanta `ArgumentError` com a correção.
  - O `database.yml` com `url` sozinha, com campos sozinhos e com `url` e
    campos juntos (os campos vencem) monta as opções certas para o
    `Sequel.connect`.
  - Cada chave nova chega às opções.
  - `driver_options` passa como Hash.
  - `user` dá erro com a dica de `username`.
  - Chave desconhecida dá erro sem mostrar valores.

**CLI:**

- O `boto check` de um projeto migrado não imprime nenhum aviso de
  migração.
- O `boto check` de um projeto com `app.use` falha com o erro do boot.

**Suítes completas**, com YJIT ligado e desligado.

## Alternativas descartadas

- **Ignorar as formas antigas sem erro:** isso desligaria plugins (inclusive
  de segurança) sem ninguém perceber.
- **Manter os avisos do `boto check` como ajuda de migração:** o erro do boot
  já mostra arquivo e correção, e manter os avisos preservaria o código que a
  1.0 quer tirar.
- **Apagar também o `Configuration#use`:** projetos não migrados teriam um
  `NoMethodError` sem explicação. Ele vira só um levantador de erro.
- **Codemod (`boto upgrade`):** são poucos arquivos por projeto, e a mensagem
  já diz o que mover. Um codemod não se paga antes de haver usuários externos.

## Questões em aberto

1. **Resolvida:** o `plugin.use :database, url:` sai, e tudo vai para o
   `database.yml`.
2. As remoções saem numa 0.37 ou só na 1.0?
3. Fora desta proposta: o selo de experimental do `boto-rb-web`, o spa da
   0040 sem `config/plugins.rb` e a recusa de `services/`. Os três não são
   depreciações e ficam como estão.
