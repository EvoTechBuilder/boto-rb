---
title: Jobs
parent: Guide
lang: en
permalink: /guide/jobs/
nav_order: 15.5
---

# Jobs

Background jobs for a project: the endpoint puts work in a queue and answers
right away, and the job runs later, in its own process. A job can also run at a
fixed time, and a long job can be split into steps that work on chunks of data.
It comes in the gem [`boto-rb-jobs`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-jobs).

The queue lives in the project's own database. A job enqueued inside a
transaction is saved in that transaction: if the transaction is rolled back,
the job is gone too.

## Install and turn it on

Add the gem to the project's `Gemfile`, run `boto bundle`, and add the plugin
to `config/plugins.rb`:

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

The plugin needs `config/database.yml`: without it, the boot stops. At start,
the gem creates its four tables (`boto_jobs`, `boto_job_schedules`,
`boto_job_instances` and `boto_job_steps`) and keeps the version of its
migrations in a control table of its own. The database user must be able to
create tables the first time.

## Your first job

Generate the job. The command writes the file in `src/jobs/` and a test
that runs it once with `perform_now`:

```sh
boto g job pedidos issue_invoice order_id:integer
```

The generated job declares its params, as an endpoint does. A value of the
wrong type raises when you call `perform_later`, not later, when the job runs:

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

Enqueue it from an endpoint or an operation:

```ruby
Pedidos::Jobs::IssueInvoice.perform_later(order_id: 42)
```

`perform_later` returns the id of the job. The plugin's worker picks it up and
runs `perform`. Pass ids and simple values, never a model object: the params are
saved as text in the database.

To run a job right away, in the current process and without the queue, use
`perform_now`. It is also the way to test the rule itself:

```ruby
Pedidos::Jobs::IssueInvoice.perform_now(order_id: 42)
```

### Inside a transaction

```ruby
order_repository.transaction do
  order = order_repository.create(day: Date.today, status: "open", total: 100, tax_id: "1")
  Pedidos::Jobs::IssueInvoice.perform_later(order_id: order.id)
end
```

The job is written in the same transaction as the order. If the transaction is
rolled back, no job exists. The job never runs before the commit, so it always
finds the order.

## Queues and how many jobs run together

`queues:` lists the queues the project has and how many jobs of each one run
**at the same time in each process that runs jobs**. The number is a limit of
concurrent jobs, not a count of queues. With `{ default: 5, batch: 1 }`:

- up to 5 jobs in the `default` queue run at the same time;
- only 1 job of the `batch` queue runs at a time, so a long batch does not take
  the slots of the short jobs.

A job uses one queue: `queue :batch` in the class, or `set(queue: :batch)` on
one enqueue. The queue must be in `queues:`:

- a job class whose `queue` is not declared fails the boot, with the name of
  the job and the declared queues;
- `set(queue: :other)` with an undeclared queue raises `ArgumentError`.

Use `set` to change the options of one enqueue:

```ruby
Pedidos::Jobs::IssueInvoice.set(wait: 600).perform_later(order_id: 42)
Pedidos::Jobs::IssueInvoice.set(wait_until: time, queue: :default, priority: 10).perform_later(order_id: 42)
```

- `wait:` delays the job by that many seconds. `wait_until:` takes a time.
  Give one or the other.
- `priority:` orders the jobs in the queue: the smaller number runs first. The
  default is `0`.

## Retry and discard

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

- `retry_on` tries again when the error is one of the classes given. `attempts:`
  counts every try, the first one included. The wait doubles after each try:
  `wait: 2` gives 2, 4, 8 and 16 seconds, and never more than one hour.
- `discard_on` ends the job without trying again and without counting it as a
  failure. Use it for an error that will never go away, like an order that was
  canceled.
- Without a rule, the first error leaves the job as `failed`.
- When `perform` returns the failed `Result` of an operation, it counts too. A
  symbol matches its `code`: `discard_on :canceled` works as a class does.

The last rule declared that matches the error decides. A failed job is kept
for you to look at, and the panel can retry it (see [The Jobs tab](#the-jobs-tab)).

## Running later and at a fixed time

A job with `schedule:` runs at a time you choose. The schedule is declared in
the class, and its block builds the params of each run:

```ruby
class Pedidos::Jobs::CloseDay < Boto::Job
  queue :batch
  param :day, Date

  schedule(at: "02:00") { |time| { day: time.to_date - 1 } }

  step Pedidos::Steps::InvoiceOpenOrders
end
```
{: data-file="apps/pedidos/src/jobs/close_day.rb" }

- `at: "HH:MM"` runs every day at that time. `cron:` takes the five fields of a
  cron line instead, like `cron: "0 2 * * 1-5"`.
- The time is the application's time zone, the `time_zone` of the Botofile.
- The block receives the time of the run and returns the params. A job without
  required params needs no block.
- With several replicas, only one job is created for each time: a unique index
  on the job and the scheduled time refuses the second one.
- If the application was down at the time, the last missed run enters the queue
  when it comes back, as long as the delay is up to one hour. A job that has
  just gained a schedule does not run for the past.
- A time that does not exist on the day the clocks change runs at the next valid
  time. A time that repeats runs once.

`schedule: false` in the plugin turns the schedules off in an environment.

## Batches: steps, chunks and resuming

A long job with lots of data is better as a batch. Instead of `perform`, it
declares steps. Each step reads items, processes them and writes them, in chunks:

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

Each part has one job:

- **Reader** gives the items one at a time. `Boto::Job::PagingReader` reads a
  query page by page. The project writes `page`, and the reader keeps the id of
  the last item it gave, so the next page starts after it. The query must order
  by `id`:

  ```ruby
  class Pedidos::Readers::InvoiceOpenOrders < Boto::Job::PagingReader
    repository :order_repository

    def page(after:, limit:)
      order_repository.open_on(params[:day], after: after, limit: limit)
    end
  end
  ```
  {: data-file="apps/pedidos/src/readers/invoice_open_orders.rb" }

  The query is a method of the project's repository:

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

  A page has 500 items by default. `page_size` in the reader changes it.
  `Boto::Job::CsvReader` reads a file line by line instead (see [CSV](#csv)).

- **Processor** turns one item into another. Returning `nil` drops the item. A
  failed `Result` (`failure`) counts for `skip_on` and `retry_on`:

  ```ruby
  class Pedidos::Processors::InvoiceOpenOrders < Boto::Job::ItemProcessor
    def process(order)
      return failure(:missing_tax_id) if order.tax_id.nil?

      { order_id: order.id, total: order.total }
    end
  end
  ```
  {: data-file="apps/pedidos/src/processors/invoice_open_orders.rb" }

- **Writer** receives a chunk of items, in the order they were read, and saves
  them:

  ```ruby
  class Pedidos::Writers::InvoiceOpenOrders < Boto::Job::ItemWriter
    repository :invoice_repository

    def write(invoices) = invoice_repository.upsert_many(invoices, unique_by: :order_id)
  end
  ```
  {: data-file="apps/pedidos/src/writers/invoice_open_orders.rb" }

In this example, a job for one day reads the open orders, builds an invoice for
each one and saves them in chunks of 500. The paid orders are left out by the
query, so they never reach the processor, and an order without a `tax_id` is
skipped.

What happens in a chunk:

1. The step reads up to `chunk` items and processes them **outside** a
   transaction.
2. It opens a transaction, calls `write`, saves the counters and the
   `checkpoint`, and commits if the job is still owned by this process.

The data and the checkpoint are saved together. So if the process stops, the
next run starts after the last committed chunk, and no chunk is written twice.
This guarantee covers only the project's database. A message or an HTTP call
made in the writer can repeat, so do those after the commit with
`after_commit`.

Steps run in order, and the job stops at the first step that fails. A step
with a single task and no items to read is a `Boto::Job::Tasklet`, with a `call`
method instead of a reader and a writer.

### Skipping and retrying items

`skip_on` drops the items that fail with the given errors, up to `limit:` of
them. Past the limit, the step fails. Each step takes **one** `skip_on`; a
second call raises when the class is loaded.

When a chunk fails with a `skip_on` error, the chunk is written again item by
item, each one in its own savepoint, so the bad item is found. The good items and
the checkpoint are saved in one commit: a crash in the middle repeats nothing.

`retry_on` in a step works like the rule of a job. The wait runs outside the
transaction, and the chunk is written again.

### Resuming and running again

Each batch is one instance, identified by the job and its params. A new run of
the same params behaves like this:

- **Not started, or failed:** it continues from the last checkpoint, skipping the
  steps that already completed.
- **Completed:** it does nothing. To run it again, pass `--again` on the
  command line, or `set(again: true)` in code. The writer must accept writing the
  same data again (for example, with `upsert_many`).
- **Running in another process:** it does nothing, and the log says so.

```sh
boto job run pedidos close_day day=2026-12-20 --again
```

`boto job run` runs the job right away, in the command's own process. It exits
with `0` when the job completes, and also when the batch was already complete.
It exits with a failure code when the job fails, and with `130` or `143` when
it is stopped by `Ctrl-C` or `SIGTERM`. A stopped batch ends its chunk and goes
back to the queue, where it resumes later.

### CSV

`Boto::Job::CsvReader` reads a CSV one record at a time, in constant memory. The
reader implements `source`, which returns the IO, and `csv` takes the options of
Ruby's `CSV` (the default is `headers: true`):

```ruby
class Pedidos::Readers::ImportOrders < Boto::Job::CsvReader
  csv headers: true, col_sep: ";"

  def source = File.open(params[:path])
end
```
{: data-file="apps/pedidos/src/readers/import_orders.rb" }

Each record is a `Hash` of texts. When the job resumes, the reader reads the file
from the start and discards the records it already consumed. If those records
changed, it raises `Boto::Job::SourceChanged`; the ones still to be read can be
corrected. A malformed line stops the step, even with `skip_on`.

### Concurrency inside a chunk

`concurrency:` is how many items of a chunk `process` handles at the same time,
in fibers. The default is 1. It only helps when the item waits for IO, such as an
HTTP call. The writer still receives the items in the order they were read.

### Shutdown and deploys

On `SIGTERM`, a process stops claiming new jobs. A batch ends its chunk and goes
back to the queue; the next process continues from where it stopped. A plain job
has the drain time to finish; if it does not finish, it is interrupted, goes back
to the queue and starts over from the beginning. A long job should therefore be
a batch.

## Where jobs run

| | Process |
|---|---|
| `boto run` (development) | the same process as the solution, in fibers |
| `boto deploy` (production) | one more process in the API's container |

In development, the jobs run in the same process as `boto run`. The reload
waits up to 5 seconds for the jobs in flight, and returns the others to the
queue. The job loop also checks for new code every second, so a change reaches
the jobs without a request. A job that blocks the reactor shows up in the warning
that the server already prints.

In production, the supervisor that starts the web processes also starts a
process for the jobs. The jobs run in their own process, so a job that uses a lot
of CPU does not block the requests. They still share the container's CPU and
memory.

- `processes:` (default `1`) is the number of jobs processes. `processes: 0`
  runs the jobs inside the web processes, for small containers. Then a heavy job
  **blocks** requests, and the slots count for each web process: with 4 web
  processes and `default: 5`, there are up to 20 jobs at once.
- A jobs process that dies comes back with a growing wait. Its deaths never
  count against the API: the API keeps running.
- Each replica of the API runs jobs. With 3 replicas and `default: 5`, there are
  up to 15 jobs at once.

### Running and failing

A process claims the ready jobs every second, by priority and by the time they
entered, up to the free slots of each queue. It takes the job with a lock on the
database: `FOR UPDATE SKIP LOCKED` on PostgreSQL, and a conditional `UPDATE` on
SQLite. It only takes jobs whose class it knows: while a deploy is in progress,
the old version does not consume a job created by the new one.

The job sends a heartbeat every 30 seconds. A job whose process has been silent
for 5 minutes goes back to the queue. After 3 deaths, it becomes `failed`, so a
job that exhausts the memory does not loop forever. A completed or discarded
job is deleted after 7 days; a `failed` job stays until you retry or delete it.

## Delivery is at least once

A job **can run more than once**: if the process dies after the effect and before
the status is saved, the job runs again. Write `perform` and the tasklets so that
a second run does no harm: use a unique key in the table, or check first whether
the effect already happened.

Do not put secrets in the params. They are stored as text in the database. The
panel masks the sensitive names, with the same filter as the telemetry, but the
database still has the value. The error saved for a failed job has its class and
its line, never the message.

## Testing

`perform_now` tests the rule of a job, without the queue. To test the queue too,
include `Boto::Job::Testing`:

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

Each test starts with the job tables of the booted projects emptied, outside any transaction, so
no test sees the jobs of another. In the `test` environment, `perform_later`
only enqueues, and nothing runs by itself. A schedule can be tested at a chosen
time:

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

- `enqueued_jobs(job = nil)` lists the queued jobs in the order they run, the
  ones that wait included. Give a class to see only its jobs.
- `run_jobs(job = nil)` runs the ready jobs, and the ones they enqueue, until
  none is ready, and returns how many ran. A job that enqueues itself forever
  stops after 1000 runs, with an error. A failed job raises its original error.
  A retry with `wait: 0` runs again in the same call; one with a wait does not.
- `travel_schedule(job, to:)` enqueues the run of a schedule at the time given,
  with the params its block builds. It returns the id, or `nil` when that time was
  already taken. It raises when the job does not run at that time.

`Boto::Job::Testing` empties the job tables, so it only runs in the `test`
environment. In any other environment it raises before touching the tables.

## The Jobs tab

The management UI shows the jobs in the **Monitor** tab, as its **Jobs**
sub-tab. The tab appears when the project has `:jobs` and `:telemetry` (see
[Telemetry and monitor]({{ '/guide/telemetry/' | relative_url }})):

- **Summary:** a chart of the jobs processed and failed over time, per project
  and per job, over the period the panel already uses.
- **Queues:** the jobs waiting, the age of the oldest one, and the slots in use.
- **Running now:** the job, its params, the queue, the process and how long it has
  been running.
- **Scheduled:** the jobs waiting, their retries (with the number of the try),
  and the next run of each `schedule`.
- **Failed:** the params, the tries, the class and line of the error, with the
  **Retry** and **Delete** buttons.
- **Batches:** one row per step, with the items read, filtered, skipped, written
  and the duration, which move while the batch runs.

The panel does not read the projects' databases. The agent sends the job data in
the `jobs` key of each batch: every 10 seconds, or 2 seconds in development.
The lists are a picture of the moment, and each send replaces the previous one.

### Retry and delete

The buttons change a failed job. The panel does not reach the database of the
project, so the action rides on the telemetry:

1. The click stores the request in the panel, which shows "sent".
2. On the next send of the project, the response to `/ingest` carries the
   requests for that project.
3. The project does the action and sends the result on the next send.

The result takes up to about 20 seconds in production. A request with no answer
in 5 minutes expires, and the panel says so.

- **Only a failed job changes.** The update checks the status in the same
  statement. A request delivered twice does nothing the second time.
- **Retry** resets the tries and puts the job back in the queue. A batch goes on
  from its last checkpoint.
- **Delete** does not exist for a batch: it would lose the point to resume from.
  `boto job prune` keeps the failed batches too, so a failed batch stays until it
  resumes and completes.

To turn the buttons on, set `panel_actions: true` in the plugin. The default is
on in development and off in the other environments. When they are off, the
buttons do not appear, and the project ignores any request it receives:

```ruby
plugin.use :jobs, queues: { default: 5, batch: 1 }, panel_actions: true
```
{: data-file="apps/pedidos/config/plugins.rb" }

In production, the panel's login protects the route: anyone who can sign in can
use the buttons. In every environment, the browser's `Origin` must match. Each
action writes a line to the project's log with the panel user. The delete button asks for confirmation.

## Command line

```sh
boto g job pedidos issue_invoice order_id:integer
boto g step pedidos invoice_open_orders
boto job list pedidos --status failed
boto job status pedidos 42
boto job retry pedidos 42
boto job run pedidos close_day day=2026-12-20 --again
boto job prune pedidos --older-than 90d
```

- `boto job list` shows the newest jobs. `--status` filters by status (`queued`,
  `running`, `completed`, `failed`, `discarded`), `--job` filters by job class and
  `--limit` sets how many lines to show.
- `boto job status` shows the details of one job: its status, its tries, the
  error, and for a batch, its steps with the counters.
- `boto job retry` puts a failed job back in the queue. It refuses a job that is
  not failed.
- `boto job run` runs a job in the current process and waits for it. Params are
  written `name=value`. Use `--again` to run a completed batch again.
- `boto job prune --older-than 90d` deletes completed batch instances older than
  the period. It takes days (`d`) or hours (`h`). A deleted batch runs again with
  the same params, so only prune the ones you no longer need. Failed batches
  stay, so they keep their point to resume from.

`boto g step` generates the step and its three parts: the reader, the processor
and the writer, each in its own folder under the same name. It also writes a test
for the processor.

If the project lacks the gem or the plugin, the generators still write the
files and print what to add.

## Out of scope for now

- Running the jobs in a separate container from the API.
- Enqueueing a job of another project. In production each service runs
  separately and may have its own database, so `perform_later` raises. Call an
  endpoint of the other project instead.
- Stopping a running job, creating a job or running a schedule outside its time
  from the panel.
- Enqueueing several jobs at once, parallel steps and conditional flows.
- Redis as a queue.
