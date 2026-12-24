---
title: Jobs
parent: Guia
lang: pt-BR
permalink: /guide/jobs/
nav_order: 15.5
---

# Jobs

Jobs em segundo plano num projeto: o endpoint põe o trabalho numa fila e responde
na hora, e o job roda depois, no próprio processo. Um job também pode rodar num
horário fixo, e um job longo pode ser dividido em steps que trabalham com lotes de
dados. Tudo vem na gem [`boto-rb-jobs`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-jobs).

A fila fica no banco do próprio projeto. Um job enfileirado dentro de uma
transação é gravado nela: se a transação for desfeita, o job some junto.

## Instalar e ligar

Declare a gem no `Gemfile` do projeto, rode `boto bundle` e ligue o plugin no
`config/plugins.rb`:

```ruby
gem "boto-rb-jobs"
```
{: data-file="apps/pedidos/Gemfile" }

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry
  plugin.use :jobs, queues: { default: 5, batch: 1 }
end
```
{: data-file="apps/pedidos/config/plugins.rb" }

O plugin precisa do `config/database.yml`: sem ele, o boot para. No start, a gem
cria as quatro tabelas dela (`boto_jobs`, `boto_job_schedules`,
`boto_job_instances` e `boto_job_steps`) e guarda a versão das próprias
migrations numa tabela de controle só dela. Na primeira vez, o usuário do banco
precisa poder criar tabelas.

## O primeiro job

Gere o job. O comando escreve o arquivo em `src/jobs/` e um teste que o roda uma
vez com `perform_now`:

```sh
boto g job pedidos issue_invoice order_id:integer
```

O job gerado declara os params, como um endpoint. Um valor do tipo errado levanta
um erro já no `perform_later`, e não depois, quando o job roda:

```ruby
class Pedidos::Jobs::IssueInvoice < Boto::Job
  repositories :order_repository, :invoice_repository
  param :order_id, Integer

  def perform(order_id:)
    order = order_repository.find(order_id)

    invoice_repository.upsert({ order_id: order.id, total: order.total }, unique_by: :order_id)
  end
end
```
{: data-file="apps/pedidos/src/jobs/issue_invoice.rb" }

Enfileire o job num endpoint ou numa operation:

```ruby
Pedidos::Jobs::IssueInvoice.perform_later(order_id: 42)
```

O `perform_later` devolve o id do job. O worker do plugin pega o job e roda o
`perform`. Passe ids e valores simples, nunca um objeto do model: os params são
gravados como texto no banco.

Para rodar um job na hora, no processo atual e sem a fila, use o `perform_now`. Ele
também é o jeito de testar a regra do job:

```ruby
Pedidos::Jobs::IssueInvoice.perform_now(order_id: 42)
```

### Dentro de uma transação

```ruby
order_repository.transaction do
  order = order_repository.create(day: Date.today, status: "open", total: 100, tax_id: "1")
  Pedidos::Jobs::IssueInvoice.perform_later(order_id: order.id)
end
```

O job é gravado na mesma transação do pedido. Se ela for desfeita, o job não
existe. O job nunca roda antes do commit, então ele sempre encontra o pedido.

## Filas e quantos jobs rodam juntos

O `queues:` lista as filas do projeto e quantos jobs de cada uma rodam **ao mesmo
tempo em cada processo que roda jobs**. O número é um limite de jobs simultâneos,
não a quantidade de filas. Com `{ default: 5, batch: 1 }`:

- até 5 jobs da fila `default` rodam ao mesmo tempo;
- só 1 job da fila `batch` roda por vez, então um lote longo não ocupa as vagas
  dos jobs curtos.

Um job usa uma fila: `queue :batch` na classe, ou `set(queue: :batch)` num
enfileiramento. A fila precisa estar no `queues:`:

- uma classe de job com uma `queue` não declarada para o boot, com o nome do job e
  as filas declaradas;
- `set(queue: :other)` com uma fila não declarada levanta `ArgumentError`.

Use o `set` para mudar as opções de um enfileiramento:

```ruby
Pedidos::Jobs::IssueInvoice.set(wait: 600).perform_later(order_id: 42)
Pedidos::Jobs::IssueInvoice.set(wait_until: time, queue: :default, priority: 10).perform_later(order_id: 42)
```

- `wait:` atrasa o job nessa quantidade de segundos. `wait_until:` recebe um
  horário. Use um ou outro.
- `priority:` ordena os jobs da fila: o menor número roda primeiro. O padrão é
  `0`.

## Repetir e descartar

```ruby
class Pedidos::Jobs::IssueInvoice < Boto::Job
  repositories :order_repository, :invoice_repository
  param :order_id, Integer

  retry_on Boto::Orm::Error, attempts: 5, wait: 2
  discard_on Pedidos::Orders::Canceled

  def perform(order_id:)
    order = order_repository.find(order_id)
    raise Pedidos::Orders::Canceled if order.status == "canceled"

    invoice_repository.upsert({ order_id: order.id, total: order.total }, unique_by: :order_id)
  end
end
```
{: data-file="apps/pedidos/src/jobs/issue_invoice.rb" }

- O `retry_on` tenta de novo quando o erro é de uma das classes dadas.
  `attempts:` conta todas as tentativas, inclusive a primeira. A espera dobra a
  cada tentativa: `wait: 2` dá 2, 4, 8 e 16 segundos, e nunca mais de uma hora.
- O `discard_on` encerra o job sem tentar de novo e sem contar como falha. Use
  para um erro que nunca vai passar, como um pedido cancelado.
- Sem uma regra, o primeiro erro deixa o job como `failed`.
- Quando o `perform` devolve o `Result` com falha de uma operation, ele também
  conta. Um símbolo casa com o `code` dele: `discard_on :canceled` funciona como
  uma classe.

Vale a última regra declarada que casa com o erro. Um job que falhou fica guardado
para você olhar, e o painel pode repeti-lo (veja [A aba Jobs](#a-aba-jobs)).

## Rodar depois e em horário fixo

Um job com `schedule` roda no horário que você escolher. O horário é declarado na
classe, e o bloco monta os params de cada execução:

```ruby
class Pedidos::Jobs::CloseDay < Boto::Job
  queue :batch
  param :day, Date

  schedule(at: "02:00") { |time| { day: time.to_date - 1 } }

  step Pedidos::Steps::InvoiceOpenOrders
end
```
{: data-file="apps/pedidos/src/jobs/close_day.rb" }

- `at: "HH:MM"` roda todo dia nesse horário. `cron:` recebe, no lugar, os cinco
  campos de uma linha de cron, como `cron: "0 2 * * 1-5"`.
- O horário é no fuso da aplicação, o `time_zone` do Botofile.
- O bloco recebe o horário da execução e devolve os params. Um job sem params
  obrigatórios não precisa de bloco.
- Com várias réplicas, só um job é criado para cada horário: um índice único no
  job e no horário recusa o segundo.
- Se a aplicação estava fora do ar no horário, a última execução perdida entra na
  fila quando ela volta, desde que o atraso seja de até uma hora. Um job que acabou
  de ganhar um horário não roda pelo passado.
- Um horário que não existe no dia da mudança do relógio roda no próximo horário
  válido. Um horário que se repete roda uma vez.

`schedule: false` no plugin desliga os horários num ambiente.

## Lotes: steps, chunks e retomada

Um job longo, com muitos dados, fica melhor como lote. No lugar do `perform`, ele
declara steps. Cada step lê itens, processa e grava, em chunks:

```ruby
class Pedidos::Steps::InvoiceOpenOrders < Boto::Job::Step
  chunk 500, concurrency: 10

  reader Pedidos::Readers::InvoiceOpenOrders
  processor Pedidos::Processors::InvoiceOpenOrders
  writer Pedidos::Writers::InvoiceOpenOrders

  skip_on :missing_tax_id, limit: 10
end
```
{: data-file="apps/pedidos/src/steps/invoice_open_orders.rb" }

Cada parte tem um papel:

- **Reader** entrega os itens um a um. O `Boto::Job::PagingReader` lê uma consulta
  página por página. O projeto escreve o `page`, e o reader guarda o id do último
  item que entregou, para a próxima página começar depois dele. A consulta precisa
  ordenar por `id`:

  ```ruby
  class Pedidos::Readers::InvoiceOpenOrders < Boto::Job::PagingReader
    repository :order_repository

    def page(after:, limit:)
      order_repository.open_on(params[:day], after: after, limit: limit)
    end
  end
  ```
  {: data-file="apps/pedidos/src/readers/invoice_open_orders.rb" }

  A consulta é um método do repository do projeto:

  ```ruby
  class Pedidos::OrderRepository < Boto::Repository
    entity Pedidos::Order
    table :orders

    def open_on(day, after:, limit:)
      scope = query.where(day: day, status: "open")
      scope = scope.where(query[:id] > after) if after
      scope.order(:id).limit(limit).all
    end
  end
  ```
  {: data-file="apps/pedidos/src/repositories/order_repository.rb" }

  Uma página tem 500 itens por padrão. `page_size` no reader muda isso. O
  `Boto::Job::CsvReader` lê um arquivo linha a linha (veja [CSV](#csv)).

- **Processor** transforma um item em outro. Devolver `nil` descarta o item. Um
  `Result` com falha (`failure`) conta para o `skip_on` e o `retry_on`:

  ```ruby
  class Pedidos::Processors::InvoiceOpenOrders < Boto::Job::ItemProcessor
    def process(order)
      return failure(:missing_tax_id) if order.tax_id.nil?

      { order_id: order.id, total: order.total }
    end
  end
  ```
  {: data-file="apps/pedidos/src/processors/invoice_open_orders.rb" }

- **Writer** recebe um chunk de itens, na ordem em que foram lidos, e os grava:

  ```ruby
  class Pedidos::Writers::InvoiceOpenOrders < Boto::Job::ItemWriter
    repository :invoice_repository

    def write(invoices) = invoice_repository.upsert_many(invoices, unique_by: :order_id)
  end
  ```
  {: data-file="apps/pedidos/src/writers/invoice_open_orders.rb" }

Neste exemplo, o job de um dia lê os pedidos abertos, monta uma fatura para cada um
e as grava em chunks de 500. A consulta deixa os pedidos pagos de fora, então eles
nem chegam ao processor, e um pedido sem `tax_id` é pulado.

O que acontece num chunk:

1. O step lê até `chunk` itens e os processa **fora** de uma transação.
2. Ele abre uma transação, chama o `write`, grava os contadores e o `checkpoint`, e
   faz o commit se o job ainda for deste processo.

Os dados e o checkpoint são gravados juntos. Se o processo para, a próxima execução
começa depois do último chunk gravado, e nenhum chunk é gravado duas vezes. Essa
garantia cobre só o banco do projeto. Uma mensagem ou uma chamada HTTP feita no
writer pode se repetir, então faça isso depois do commit, com `after_commit`.

Os steps rodam em ordem, e o job para no primeiro que falhar. Um step com uma única
tarefa, sem itens para ler, é um `Boto::Job::Tasklet`, com um método `call` no lugar
do reader e do writer.

### Pular e repetir itens

O `skip_on` descarta os itens que falham com os erros dados, até `limit:` deles.
Acima do limite, o step falha. Cada step aceita **um** `skip_on`; uma segunda
chamada levanta um erro quando a classe é carregada.

Quando um chunk falha com um erro do `skip_on`, ele é gravado de novo item a item,
cada um no próprio savepoint, para achar o item ruim. Os itens bons e o checkpoint
são gravados num só commit: uma queda no meio não repete nada.

O `retry_on` num step funciona como a regra de um job. A espera roda fora da
transação, e o chunk é gravado de novo.

### Retomar e rodar de novo

Cada lote é uma instância, identificada pelo job e pelos params dele. Uma nova
execução com os mesmos params se comporta assim:

- **Não começou, ou falhou:** continua do último checkpoint e pula os steps que já
  terminaram.
- **Concluído:** não faz nada. Para rodar de novo, passe `--again` na linha de
  comando ou `set(again: true)` no código. O writer precisa aceitar gravar os mesmos
  dados outra vez (por exemplo, com `upsert_many`).
- **Rodando em outro processo:** não faz nada, e o log avisa.

```sh
boto job run pedidos close_day day=2026-12-20 --again
```

O `boto job run` roda o job na hora, no processo do comando. Ele sai com `0` quando o
job termina, e também quando o lote já estava concluído. Sai com um código de falha
quando o job falha, e com `130` ou `143` quando é parado por `Ctrl-C` ou `SIGTERM`.
Um lote parado termina o chunk e volta para a fila, de onde é retomado depois.

### CSV

O `Boto::Job::CsvReader` lê um CSV um registro por vez, com memória constante. O
reader implementa o `source`, que devolve o IO, e o `csv` recebe as opções do `CSV`
do Ruby (o padrão é `headers: true`):

```ruby
class Pedidos::Readers::ImportOrders < Boto::Job::CsvReader
  csv headers: true, col_sep: ";"

  def source = File.open(params[:path])
end
```
{: data-file="apps/pedidos/src/readers/import_orders.rb" }

Cada registro é um `Hash` de textos. Na retomada, o reader lê o arquivo do começo e
descarta os registros que já consumiu. Se esses registros mudaram, ele levanta
`Boto::Job::SourceChanged`; os que ainda não foram lidos podem ser corrigidos. Uma
linha malformada para o step, mesmo com `skip_on`.

### Itens ao mesmo tempo num chunk

`concurrency:` é quantos itens de um chunk o `process` trata ao mesmo tempo, em
fibers. O padrão é 1. Só ajuda quando o item espera por IO, como uma chamada HTTP. O
writer continua recebendo os itens na ordem em que foram lidos.

### Shutdown e deploys

Num `SIGTERM`, o processo para de pegar jobs novos. Um lote termina o chunk e volta
para a fila; o próximo processo continua de onde ele parou. Um job simples tem o
tempo do drain para terminar; se não termina, é interrompido, volta para a fila e
recomeça do início. Por isso, um job longo deve ser um lote.

## Onde os jobs rodam

| | Processo |
|---|---|
| `boto run` (development) | o mesmo processo da solution, em fibers |
| `boto deploy` (produção) | um processo a mais no container da API |

Em development, os jobs rodam no mesmo processo do `boto run`. O reload espera até 5
segundos pelos jobs em andamento e devolve os outros à fila. O laço de jobs também
procura código novo a cada segundo, então uma mudança chega aos jobs sem um request.
Um job que bloqueia o reactor aparece no aviso que o servidor já imprime.

Em produção, o supervisor que sobe os processos web também sobe um processo para os
jobs. Eles rodam no próprio processo, então um job que usa muita CPU não bloqueia os
requests. Os dois ainda dividem a CPU e a memória do container.

- `processes:` (padrão `1`) é o número de processos de jobs. `processes: 0` roda os
  jobs dentro dos processos web, para containers pequenos. Nesse caso, um job pesado
  **bloqueia** requests, e as vagas valem para cada processo web: com 4 processos web
  e `default: 5`, são até 20 jobs ao mesmo tempo.
- Um processo de jobs que morre volta com uma espera crescente. As mortes dele nunca
  contam contra a API: ela continua no ar.
- Cada réplica da API roda jobs. Com 3 réplicas e `default: 5`, são até 15 jobs ao
  mesmo tempo.

### Execução e falha

Um processo pega os jobs prontos a cada segundo, por prioridade e por ordem de
entrada, até as vagas livres de cada fila. Ele pega o job com uma trava no banco:
`FOR UPDATE SKIP LOCKED` no PostgreSQL e um `UPDATE` condicional no SQLite. Só pega
jobs cuja classe ele conhece: durante um deploy, a versão antiga não consome um job
criado pela nova.

O job manda um sinal de vida a cada 30 segundos. Um job cujo processo ficou calado
por 5 minutos volta para a fila. Depois de 3 mortes, ele vira `failed`, para um job
que esgota a memória não rodar para sempre. Um job concluído ou descartado é apagado
depois de 7 dias; um job `failed` fica até você repeti-lo ou apagá-lo.

## A entrega é pelo menos uma vez

Um job **pode rodar mais de uma vez**: se o processo morre depois do efeito e antes de
o status ser gravado, o job roda de novo. Escreva o `perform` e os tasklets de um jeito
que uma segunda execução não faça mal: use uma chave única na tabela, ou confira antes
se o efeito já aconteceu.

Não ponha segredos nos params. Eles são gravados como texto no banco. O painel mascara
os nomes sensíveis, com o mesmo filtro da telemetria, mas o banco continua com o valor.
O erro gravado de um job que falhou tem a classe e a linha, nunca a mensagem.

## Testes

O `perform_now` testa a regra de um job, sem a fila. Para testar também a fila, inclua
o `Boto::Job::Testing`:

```ruby
require "test_helper"

class Pedidos::Jobs::IssueInvoiceTest < Minitest::Test
  include Boto::Job::Testing

  def test_issues_the_invoice_of_the_order
    Pedidos::OrderRepository.test_transaction do
      Pedidos::Jobs::IssueInvoice.perform_now(order_id: create_order.id)

      assert_equal [100], Pedidos::InvoiceRepository.all.map(&:total)
    end
  end

  def test_a_canceled_order_is_discarded
    Pedidos::OrderRepository.test_transaction do
      Pedidos::Jobs::IssueInvoice.perform_later(order_id: create_order(status: "canceled").id)

      assert_equal 1, run_jobs
      assert_empty Pedidos::InvoiceRepository.all
      assert_empty enqueued_jobs
    end
  end

  private

  def create_order(status: "open")
    Pedidos::OrderRepository.create(day: Date.new(2026, 12, 20), status: status, total: 100, tax_id: "123")
  end
end
```
{: data-file="apps/pedidos/test/jobs/issue_invoice_test.rb" }

Cada teste começa com as tabelas de jobs dos projetos carregados vazias, fora de
qualquer transação, então nenhum teste vê os jobs de outro. No ambiente `test`, o
`perform_later` só enfileira, e nada roda sozinho. Um horário pode ser testado num
momento escolhido:

```ruby
require "test_helper"

class Pedidos::Jobs::CloseDayTest < Minitest::Test
  include Boto::Job::Testing

  def test_the_schedule_closes_the_day_before
    Pedidos::OrderRepository.test_transaction do
      travel_schedule(Pedidos::Jobs::CloseDay, to: Time.utc(2026, 12, 24, 2, 0))

      assert_equal [{ day: Date.new(2026, 12, 23) }], enqueued_jobs(Pedidos::Jobs::CloseDay).map(&:params)
    end
  end
end
```
{: data-file="apps/pedidos/test/jobs/close_day_test.rb" }

- `enqueued_jobs(job = nil)` lista os jobs na fila, na ordem em que rodam, inclusive os
  que esperam. Passe uma classe para ver só os jobs dela.
- `run_jobs(job = nil)` roda os jobs prontos, e os que eles enfileiram, até não sobrar
  nenhum pronto, e devolve quantos rodaram. Um job que se enfileira para sempre para
  depois de 1000 execuções, com um erro. Um job que falha levanta o erro original. Uma
  nova tentativa com `wait: 0` roda na mesma chamada; uma com espera, não.
- `travel_schedule(job, to:)` enfileira a execução de um horário no momento dado, com os
  params que o bloco monta. Devolve o id, ou `nil` quando esse horário já foi criado.
  Levanta um erro quando o job não roda nesse horário.

O `Boto::Job::Testing` esvazia as tabelas de jobs, então só roda no ambiente `test`. Em
qualquer outro, ele levanta um erro antes de tocar nas tabelas.

## A aba Jobs

O management UI mostra os jobs na aba **Monitor**, na sub-aba **Jobs**. Ela aparece
quando o projeto tem `:jobs` e `:telemetry` (veja
[Telemetria e monitor]({{ '/guide/telemetry/' | relative_url }})):

- **Resumo:** um gráfico dos jobs processados e com falha ao longo do tempo, por projeto
  e por job, no período que o painel já usa.
- **Filas:** os jobs esperando, a idade do mais antigo e as vagas em uso.
- **Rodando agora:** o job, os params, a fila, o processo e há quanto tempo ele roda.
- **Agendados:** os jobs esperando, as novas tentativas (com o número de cada uma) e a
  próxima execução de cada `schedule`.
- **Falhas:** os params, as tentativas, a classe e a linha do erro, com os botões
  **Repetir** e **Apagar**.
- **Lotes:** uma linha por step, com os itens lidos, filtrados, pulados e gravados e a
  duração, que andam enquanto o lote roda.

O painel não lê o banco dos projetos. O agente manda os dados dos jobs na chave `jobs`
de cada lote da telemetria: a cada 10 segundos, ou 2 segundos em development. As listas
são uma foto do momento, e cada envio substitui o anterior.

### Repetir e apagar

Os botões mudam um job que falhou. O painel não alcança o banco do projeto, então a
ação vai de carona na telemetria:

1. O clique grava o pedido no painel, que mostra "enviado".
2. No próximo envio do projeto, a resposta do `/ingest` leva os pedidos daquele
   projeto.
3. O projeto faz a ação e manda o resultado no envio seguinte.

O resultado leva até cerca de 20 segundos em produção. Um pedido sem resposta em 5
minutos expira, e o painel avisa.

- **Só um job que falhou muda.** O update confere o status no mesmo comando. Um pedido
  entregue duas vezes não faz nada na segunda.
- **Repetir** zera as tentativas e devolve o job à fila. Um lote continua do último
  checkpoint.
- **Apagar** não existe para um lote: ele perderia o ponto de retomada. O
  `boto job prune` também mantém os lotes que falharam, então um lote com falha fica até
  ser retomado e concluído.

Para ligar os botões, use `panel_actions: true` no plugin. O padrão é ligado em
development e desligado nos outros ambientes. Desligados, os botões não aparecem, e o
projeto ignora qualquer pedido que receba:

```ruby
plugin.use :jobs, queues: { default: 5, batch: 1 }, panel_actions: true
```
{: data-file="apps/pedidos/config/plugins.rb" }

Em produção, o login do painel protege a rota: quem consegue entrar pode usar os botões.
Em todo ambiente, o `Origin` do navegador precisa bater. Cada ação escreve uma linha no
log do projeto com o usuário do painel. O botão de apagar pede confirmação.

## Linha de comando

```sh
boto g job pedidos issue_invoice order_id:integer
boto g step pedidos invoice_open_orders
boto job list pedidos --status failed
boto job status pedidos 42
boto job retry pedidos 42
boto job run pedidos close_day day=2026-12-20 --again
boto job prune pedidos --older-than 90d
```

- `boto job list` mostra os jobs mais novos. `--status` filtra pelo status (`queued`,
  `running`, `completed`, `failed`, `discarded`), `--job` filtra pela classe do job e
  `--limit` define quantas linhas mostrar.
- `boto job status` mostra os detalhes de um job: o status, as tentativas, o erro e, num
  lote, os steps com os contadores.
- `boto job retry` devolve à fila um job que falhou. Ele recusa um job que não falhou.
- `boto job run` roda um job no processo atual e espera por ele. Os params são escritos
  `nome=valor`. Use `--again` para rodar de novo um lote concluído.
- `boto job prune --older-than 90d` apaga as instâncias de lote concluídas há mais tempo
  que o período. Aceita dias (`d`) ou horas (`h`). Um lote apagado roda de novo com os
  mesmos params, então apague só os que não precisa mais. Os lotes que falharam ficam,
  com o ponto de retomada.

O `boto g step` gera o step e as três partes dele: o reader, o processor e o writer, cada
um na própria pasta, com o mesmo nome. Ele também escreve um teste do processor.

Se o projeto não tem a gem ou o plugin, os geradores escrevem os arquivos mesmo assim e
imprimem o que falta acrescentar.

## Fora de escopo por enquanto

- Rodar os jobs num container separado do da API.
- Enfileirar um job de outro projeto. Em produção cada serviço roda separado e pode ter o
  próprio banco, então o `perform_later` levanta um erro. Chame um endpoint do outro
  projeto.
- Parar um job em andamento, criar um job ou rodar um `schedule` fora de hora pelo painel.
- Enfileirar vários jobs de uma vez, steps em paralelo e fluxos condicionais.
- Redis como fila.
