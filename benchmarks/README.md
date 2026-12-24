# Benchmarks do Boto

Compara o Boto com Roda e Sinatra em dois cenários: `hello` (`GET /` com JSON fixo) e `db` (`GET /users/:id` lendo um SQLite em memória: no Boto pela camada `Boto::Orm` da `boto-rb-data`, em Roda e Sinatra pelo Sequel, que é o que os usuários deles rodam). Cada app roda num falcon próprio, com 50 conexões. Também mede alocações por request.

`db_schema` é o `db` com `returns` de um schema (`id` e `name`), e mede o custo do `returns`. Só existe para o Boto: Roda e Sinatra não têm equivalente, então não serve para comparar frameworks.

`db_repository` é o `db_schema` com a leitura feita pelo `Boto::Repository` da boto-rb-data (sobre a mesma camada `Boto::Orm`), e mede o custo do Repository em cima do pool puro. Só para o Boto; sem a pasta `gems/boto-rb-data` (bases antigas) o cenário é pulado com um aviso.

`db_repository_postgres` é o `db_repository` num PostgreSQL de verdade, em `BOTO_TEST_POSTGRES_URL` (a mesma variável dos testes das gems; a tabela `users` é recriada). Sem a variável, o cenário é pulado com um aviso. No macOS, ponha `?gssencmode=disable` na URL: sem isso o libpq carrega o Kerberos antes do fork do falcon e o processo cai.

`repository_allocations.rb` mede alocações e tempo por chamada de `find`, `where` (20 linhas) e `create` direto no Repository, sem servidor: `bundle exec ruby repository_allocations.rb`. A linha de base do Sequel está em `results/2026-12-11-sequel-baseline.md`.

A comparação completa da camada de dados (boto-rb-data, Sequel e ActiveRecord, no PostgreSQL: microbenchmark, concorrência, escalabilidade e carga sustentada) é uma suíte à parte, com Gemfile e Docker próprios: `orm/README.md`.

`db_auth` é o `db` com os plugins `:auth` (bearer) e `:rate_limit` do boto-rb-security, e mede o custo deles (o limite é alto, então nada é bloqueado). Só para o Boto; as requisições mandam `Authorization: Bearer bench-token`.

`db_auth_redis` é o `db_auth` com o rate limit contando no Redis (`Boto::Redis::RateLimitStore`, banco 15 ou `REDIS_URL`), e mede o custo do round trip ao Redis comparado ao contador em memória do `db_auth`. Só para o Boto e precisa de um Redis acessível; sem ele o cenário é pulado com um aviso.

`io` é o `hello` com duas esperas de 20 ms em sequência (`sleep`, que sob o Falcon cede ao reactor como um IO). Só para o Boto. Mede a espera em si: não entra na contagem de alocações.

`hello_telemetry` é o `hello` com o plugin `:telemetry` da boto-rb-telemetry ligado, com `log: false` e um `transport` que descarta cada lote: o agente coleta as séries, os traces amostrados e os erros de cada request, e a montagem do lote entra na medida; o envio e a rede, não. Não lê o `BOTO_MONITOR_*` da máquina. `hello_telemetry_plugins` é o mesmo com dois plugins que só repassam o request depois do `:telemetry` (um global e um de endpoint), para medir o custo dos spans de plugin. Os dois são só para o Boto; sem `gems/boto-rb-telemetry` (bases antigas) são pulados com um aviso. Entram na contagem de alocações.

`io_concurrently` é o `io` com as duas esperas dentro de `concurrently`, que roda os blocos em fibers paralelas com o fiber scheduler. Espera-se ~2x o req/s do `io`. Só para o Boto; sem `gems/boto-rb/lib/boto/concurrency.rb` (bases antigas) o cenário é pulado com um aviso. Também fica fora das alocações.

`web_page` é o `GET /cart` de uma view da boto-rb-web (`apps/boto/web/`): a página com 50 produtos num layout completo. `web_action` é o `POST /_boto/web` que soma 1 no contador do carrinho com o envelope do protocolo; o snapshot vem do `data-snapshot` da própria página, buscada uma vez antes da medição (fora dela). Só para o Boto; sem `gems/boto-rb-web` (bases antigas) os dois são pulados com um aviso. Entram na contagem de alocações.

`web_layout` é o `web_page` com um layout próprio (`apps/boto/web_layout/`) que renderiza o componente `bench-counter` (um `state` e um `input`) em toda página, e mede o custo do componente no layout (proposta 0067). Só para o Boto; sem `gems/boto-rb-web` (bases antigas) ou sem `gems/boto-rb-web/lib/boto/web/layouts/component_tags.rb` (base sem a 0067) é pulado com um aviso. Entra na contagem de alocações.

## Comparação na CI

A CI mede a base, mede a mudança e compara. O runner muda de velocidade no meio, então o que regride é medido de novo na ordem inversa (a mudança primeiro), e só falha a regressão que aparece nas duas ordens. Para medir só alguns cenários: `BENCH_ONLY=web_action,web_layout bundle exec ruby run.rb`.

## Cenário `sse` (server-sent events)

Não cabe no modelo request/resposta do `run.rb`, então tem script próprio:

```sh
RUBY_YJIT_ENABLE=1 bundle exec ruby sse.rb
```

Sobe `apps/boto/sse.ru` (um falcon, `:pubsub` em memória): `GET /channels/:channel` segura um stream que repassa o
que `POST /publish/:channel` publica, com a hora do publish no evento. Mede a memória (RSS) e a CPU com 0, 1 000 e
5 000 streams parados; a latência de entrega (p50/p99) com 1, 100 e 1 000 assinantes num canal; as entregas por
segundo de uma rajada (200 eventos para 1 000 assinantes); e a latência de 100 leitores ao lado de um que não lê.
Os connects vão em lotes de 100, porque o macOS limita o backlog de `listen` a `kern.ipc.somaxconn` (128).

Fora do script (medir à mão quando mudar): vários processos com o store Redis, o tempo do `subscribe` de um canal
novo no Redis e a recuperação depois de derrubar o Redis.

Referência (2026-12-03, Apple Silicon, Ruby 4.0, YJIT; vale só para comparar na mesma máquina):

| Medida | Resultado |
| --- | --- |
| Memória por stream parado | ~111 KiB (1 000 streams) e ~122 KiB (5 000) |
| Latência, 1 / 100 / 1 000 assinantes | p50 0,5 / 2,4 / 11,4 ms; p99 16,5 / 9,2 / 182 ms |
| Rajada | ~57 mil entregas/s |
| 100 leitores ao lado de um parado | p50 2,6 ms, p99 6,8 ms |

O `max_connections` padrão (1 000) fica: são ~110 MiB por processo, e acima disso o p99 de entrega cresce rápido
num canal grande.

## Cenário `websocket`

Também tem script próprio (WebSocket, RFC 6455, sem o modelo request/resposta):

```sh
RUBY_YJIT_ENABLE=1 bundle exec ruby websocket.rb
```

Sobe `apps/boto/websocket.ru` (um falcon, `:pubsub` em memória): `GET /live/:channel` abre um socket que ecoa o que
o cliente manda e repassa o que `POST /publish/:channel` publica. Cada mensagem leva a hora do envio, então o cliente
mede a latência. Mede a memória (RSS) com 1 000 sockets parados; os ecos por segundo e a latência de ida e volta
(p50/p99) com 1, 100 e 1 000 clientes mandando em série (uma mensagem por vez cada); e a latência de entrega (p50/p99)
de um publish com 1, 100 e 1 000 inscritos num canal. Os limites do `app.streams` e o `messages_per_second` do
`app.sockets` sobem no app, para o benchmark medir o processo e não o limite padrão (50 mensagens por segundo).

Referência (2026-12-21, Apple Silicon, Ruby 4.0, YJIT, mediana de 3 rodadas; vale só para comparar na mesma máquina):

| Medida | Resultado |
| --- | --- |
| Memória por socket parado (1 000 sockets) | ~241 KiB (207 a 241) |
| Ecos por segundo, 1 / 100 / 1 000 clientes em série | 975 / 14,7 mil / 4,3 mil |
| Latência do eco (ida e volta), 1 / 100 / 1 000 clientes | p50 0,17 / 5,9 / 224 ms; p99 16 / 19 / 295 ms |
| Latência de entrega, 1 / 100 / 1 000 inscritos | p50 0,5 / 3,2 / 11,4 ms; p99 16 / 11 / 47 ms |

Um socket parado custa o dobro de um stream SSE: além da fiber do request, ele tem a do heartbeat e uma por `relay`.
Com o `max_connections` padrão (1 000), são ~240 MiB por processo. O cliente do benchmark é um processo Ruby só, então
os números com 1 000 clientes incluem o custo dele.

## Instalação

```sh
cd benchmarks
bundle install
```

Para medir outra cópia do repo (por exemplo a branch base, no CI), aponte `BOTO_ROOT` para a raiz dela antes do `bundle install`.

A carga usa `wrk` se estiver no PATH; senão usa `ab` (vem com o macOS e o Apache).

## Rodar

```sh
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb            # 3 rodadas por combinação
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --quick    # 1 rodada, carga menor, para teste local
bundle exec ruby allocations.rb                       # só alocações por request
```

Os resultados saem em `results/latest.json`.

## Baseline e comparação

```sh
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --save-baseline   # grava results/baseline.json
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --compare         # compara o boto com o baseline
```

Regressão: req/s caiu mais de 10% (as rodadas num runner compartilhado do CI variam ~7%), p99 subiu mais de 5%, ou alocações por request aumentaram. Nesse caso o script sai com código 1. Sem baseline, avisa e sai com 0. `--compare` e `--save-baseline` podem vir juntos: a comparação roda antes de gravar.

Compare sempre com o mesmo `RUBY_YJIT_ENABLE` com que gravou o baseline: o YJIT muda as alocações por request.

## Testes

```sh
bundle exec ruby -Itest -e 'Dir["test/**/*_test.rb"].sort.each { |f| require File.expand_path(f) }'
```

## Atenção

Números de máquinas diferentes não são comparáveis. Compare só resultados gerados na mesma máquina, com o mesmo Ruby e o mesmo YJIT.
