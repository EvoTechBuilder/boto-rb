# 0076: prepared statements no PostgreSQL da `boto-rb-data`

Status: aprovada (2026-12-17). Plano: [2026-12-17-postgres-prepared-statements](../plans/2026-12-17-postgres-prepared-statements.md).

## Problema

O adapter PostgreSQL da `Boto::Orm` manda toda consulta por `exec_params`
(protocolo estendido sem nome). A cada chamada, o servidor faz o parse, a
análise e o plano do SQL de novo, mesmo quando o SQL é sempre igual. É o
caso do `find`, do `where` com igualdade e do `update` por id, que o
Repository já guarda como um `Boto::Orm::Statement` por formato.

Medido em 2026-12-17, com o driver `pg` puro, PostgreSQL 17 local, em duas
rodadas:

| consulta | `exec_params` (hoje) | SQL com o valor dentro (como o Sequel) | `exec_prepared` |
| --- | --- | --- | --- |
| `find` (1 linha) | 119 a 137 µs | 109 a 131 µs | 98 a 119 µs |
| `where_100` (100 linhas) | 254 a 264 µs | — | 215 a 241 µs |

- **O Ruby não é o gargalo:** do `repo.find` (146 µs), 0,6 µs são da
  `boto-rb-data`; o resto é driver e banco.
- **De onde vem a vantagem do Sequel:** ele ganha do boto no `find` (36 mil
  contra 29 mil ops/s no container) só pelo protocolo.
- **O ganho com prepared:** 15 a 18% no `find` e 5 a 18% no `where_100`.

O SQLite já guarda os statements preparados por conexão
(`Adapters::Sqlite::StatementCache`); o PostgreSQL ficou sem isso.

## API pública

Nada muda no código do usuário: o adapter prepara sozinho o SQL que se
repete na mesma conexão. A opção nova só serve para desligar:

```yaml
# config/database.yml
production:
  url: <%= env.fetch("DATABASE_URL") %>
  pool: 10
  prepared_statements: false   # PgBouncer em modo transaction sem suporte a prepared
```

```ruby
# Fora do :database (a camada sozinha)
pool = Boto::Orm.connect(url, size: 10, prepared_statements: false)
pool.select("SELECT * FROM orders WHERE id = $1", [42]) # sempre exec_params
```

Assinaturas:

- **`Boto::Orm.connect`:** ganha `prepared_statements: true`. O SQLite aceita
  a opção e a ignora, porque o driver dele já guarda os statements.
- **`config/database.yml`:** ganha a chave `prepared_statements`
  (`true`/`false`). O `ConnectionSettings` confere o tipo, com a mesma
  mensagem de chave inválida das outras.

## Comportamento

- **Quando preparar:** o adapter prepara o SQL na segunda vez que ele roda
  na mesma conexão. A primeira vai por `exec_params`, então uma consulta
  única (um `IN` com tamanho novo, um SQL cru) não paga a ida a mais do
  `PREPARE`. Da segunda vez em diante, sai por `exec_prepared`. É o mesmo
  limiar do `prepareThreshold` do driver JDBC, mas em 2.
- **Cache por conexão, com LRU:**
  - cada adapter guarda até 256 statements (`STATEMENT_LIMIT`);
  - o mais antigo sai com `DEALLOCATE`;
  - o nome é `boto_<n>`, com o contador do próprio adapter;
  - a contagem de usos dos SQLs ainda não preparados tem o mesmo limite.
- **Conexão descartada:** o pool descarta a conexão morta (`alive?`) e o
  cache vai junto, porque é do adapter.
- **Schema que mudou:** o PostgreSQL recusa um prepared cujo resultado mudou
  de forma (`cached plan must not change result type`, SQLSTATE `0A000`),
  por exemplo depois de um `ALTER TABLE` ou de uma migration no mesmo
  processo. O adapter tira o statement do cache (`DEALLOCATE`) e:
  - **fora de transação:** prepara e roda de novo uma vez;
  - **dentro de transação:** levanta o erro traduzido, porque a transação
    já foi abortada pelo banco. A próxima chamada prepara de novo.
- **`execute` e `insert`** passam pelo mesmo cache. O `update` por id, o
  `create` e o `delete` do Repository também têm SQL fixo.
- **Instrumentação** sem mudança: o evento leva o mesmo SQL. O trace do
  `:telemetry` e o N+1 não percebem a troca.

## Estrutura

Gem `boto-rb-data`:

- **`lib/boto/orm/adapters/postgres/statement_cache.rb`** (novo):
  `Boto::Orm::Adapters::Postgres::StatementCache`, que cuida de três coisas:
  - o limiar de uso;
  - o LRU com `DEALLOCATE` do mais antigo;
  - o nome de cada statement.

  É Ruby puro, sem IO: recebe a conexão para o `prepare` e o `DEALLOCATE`
  e é testável com um dublê.
- **`lib/boto/orm/adapters/postgres.rb`:** o `with_result` pede ao cache
  `exec_params` ou `exec_prepared` e trata o `0A000`. O
  `connect(prepared_statements:)` cria o cache ou não.
- **`lib/boto/orm.rb`, `lib/boto/orm/pool.rb`:** repassam a opção ao adapter.
- **`lib/boto/database/connection_settings.rb`, `connections.rb`:** a chave
  `prepared_statements` do `database.yml`, levada ao `Boto::Orm.connect`.

## Fase do roadmap

3.0 (em preparação), junto com a camada `Boto::Orm`. Nada disso foi lançado
ainda, então o padrão ligado entra sem depreciação.

## Performance

- **No boot:** nada. O cache nasce vazio em cada conexão, no `start` de cada
  worker, depois do fork.
- **Por consulta:** uma busca no Hash pelo SQL, sem alocar nada.
  - A chave é a `String` do SQL, a mesma congelada que o `Statement` guarda.
  - No acerto, o LRU reinsere a chave no Hash (delete e store), também sem
    alocar.
  - O teste de alocação confere que o `find` no PostgreSQL aloca o mesmo
    número de objetos com e sem o cache.
- **Na segunda execução de cada SQL por conexão:** uma ida a mais ao banco,
  o `PREPARE`. Com pool de 10 e 30 formatos de consulta, são 300 idas a mais
  na vida do processo.
- **Meta, medida na suíte `benchmarks/orm` (micro, PostgreSQL):**
  - o p50 do `find` cai pelo menos 10% e fica abaixo do Sequel;
  - o `where_1`, o `update` e o `create` não pioram;
  - a carga concorrente não regride.
- **Risco conhecido, o plano genérico:**
  - depois de 5 execuções, o PostgreSQL pode trocar o plano por valor por um
    plano genérico, pior em dados muito desiguais;
  - quem tiver esse caso desliga por projeto (`prepared_statements: false`)
    ou usa `plan_cache_mode` no banco;
  - o guia de banco do site explica as duas saídas.

## Segurança

- **Os valores continuam em binds:** o `exec_prepared` recebe os mesmos
  binds do `exec_params`, e nada é interpolado no SQL.
- **O nome do statement não vem do usuário:** é `boto_<n>`, com o contador
  do adapter.
- **O tamanho é limitado:** o LRU impede que um SQL montado com dados (um
  `IN` com cada tamanho possível) faça a memória da conexão no servidor
  crescer sem fim.

## Compatibilidade

- **Para quem usa:** é a 3.0, que ainda não saiu, então não há quebra para
  quem já usa uma versão lançada. A entrada fica em `Changed` no CHANGELOG:
  "o PostgreSQL prepara o SQL que se repete; `prepared_statements: false`
  desliga".
- **PgBouncer em modo transaction:**
  - **antes da 1.21:** não aceita prepared do protocolo; precisa do
    `prepared_statements: false`, e o guia de banco do site, nas duas
    línguas, avisa isso;
  - **da 1.21 em diante:** aceita, com `max_prepared_statements` no
    PgBouncer.

## Testes planejados

- **`test/boto/orm/adapters/postgres/statement_cache_test.rb`** (dublê de
  conexão, sem banco):
  - prepara na segunda vez, não na primeira;
  - com 257 SQLs, o mais antigo sai com `DEALLOCATE`;
  - o nome é único por adapter.
- **`test/boto/orm/adapters/postgres_test.rb`** (banco real):
  - a segunda execução aparece em `pg_prepared_statements`;
  - com `prepared_statements: false`, nada aparece;
  - um `ALTER TABLE ... ADD COLUMN` entre duas execuções de `SELECT *`:
    - fora de transação, a segunda volta certa;
    - dentro de transação, levanta e a seguinte funciona;
  - o `find` aloca o mesmo número de objetos com e sem o cache.
- **`test/boto/database/connection_settings_test.rb`:** a chave
  `prepared_statements` é aceita e um valor que não é booleano é recusado.
- **Contrato dos adapters:** a suíte inteira roda com o cache ligado (o
  padrão). Um teste a mais roda o contrato com ele desligado.
- **Benchmark:** a suíte `benchmarks/orm` antes e depois, com o relatório em
  `benchmarks/results/`.

## Alternativas descartadas

- **Interpolar os valores no SQL, como o Sequel:** é mais lento que o
  prepared (tabela acima) e põe o escape dos valores nas nossas mãos.
- **Preparar tudo na primeira execução:** paga um `PREPARE` por SQL que só
  roda uma vez.
- **Preparar no `Statement` do Repository, no boot:** cada conexão precisaria
  de todos os statements, inclusive os que nunca roda, e o builder ficaria de
  fora.
- **Cache sem limite:** um SQL montado com dados faria a memória crescer sem
  fim, no servidor e no processo.
