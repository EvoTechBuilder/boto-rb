# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # A batch in the format of the plan. Every call builds new objects, so a test can change its copy freely.
      module BatchFixture
        def self.batch(overrides = {})
          {
            "version" => 1,
            "service" => "pedidos",
            "instance" => "pedidos-7c9f-1",
            "process" => 4211,
            "boto" => "0.27.0",
            "started_at" => "2026-12-01T12:00:00Z",
            "from" => "2026-12-01T14:00:00Z",
            "to" => "2026-12-01T14:00:10Z",
            "routes" => [route],
            "operations" => [operation],
            "in_flight" => 3,
            "errors" => [error],
            "n_plus_ones" => [],
            "traces" => [trace],
            "runtime" => runtime
          }.merge(overrides)
        end

        def self.route(changes = {})
          { "verb" => "GET", "route" => "/orders/:id", "status" => 200, "count" => 120, "sum" => 1.82,
            "buckets" => buckets }.merge(changes)
        end

        def self.operation(changes = {})
          { "name" => "Pedidos::Orders::Create", "result" => "success", "count" => 30, "sum" => 2.1,
            "buckets" => buckets }.merge(changes)
        end

        def self.error(changes = {})
          { "fingerprint" => "Boto::Orm::ConnectionError@operations/orders/create.rb:18",
            "class" => "Boto::Orm::ConnectionError", "message" => "connection refused",
            "location" => "operations/orders/create.rb:18", "verb" => "POST", "route" => "/orders", "count" => 4,
            "first_at" => "2026-12-01T13:50:00Z", "last_at" => "2026-12-01T14:00:05Z",
            "backtrace" => ["operations/orders/create.rb:18"],
            "trace_id" => "4bf92f3577b34da6a3ce929d0e0e4736" }.merge(changes)
        end

        def self.n_plus_one(changes = {})
          { "fingerprint" => "GET /orders/:id|SELECT * FROM products WHERE id = ?", "verb" => "GET",
            "route" => "/orders/:id", "sql" => "SELECT * FROM products WHERE id = ?", "count" => 1,
            "max_repeats" => 40, "first_at" => "2026-12-01T13:50:00Z", "last_at" => "2026-12-01T14:00:05Z",
            "trace_id" => "4bf92f3577b34da6a3ce929d0e0e4736" }.merge(changes)
        end

        def self.page(changes = {})
          { "route" => "/pedidos/:id", "metric" => "LCP", "count" => 80, "sum" => 2310, "buckets" => buckets }
            .merge(changes)
        end

        def self.browser_call(changes = {})
          { "ref" => "pedidos", "operation" => "ordersShow", "status" => 200, "count" => 12, "sum" => 1840,
            "buckets" => buckets }.merge(changes)
        end

        def self.browser_error(changes = {})
          { "fingerprint" => "TypeError@app/orders.js:12", "class" => "TypeError", "message" => "x is undefined",
            "location" => "app/orders.js:12", "route" => "/pedidos/:id", "count" => 3,
            "first_at" => "2026-12-01T13:50:00Z", "last_at" => "2026-12-01T14:00:05Z",
            "backtrace" => ["app/orders.js:12"], "browsers" => { "Chrome 131" => 2, "Safari 18" => 1 } }
            .merge(changes)
        end

        def self.trace(changes = {})
          { "trace_id" => "4bf92f3577b34da6a3ce929d0e0e4736", "parent_id" => "00f067aa0ba902b7", "verb" => "POST",
            "route" => "/orders", "path" => "/orders", "status" => 201, "started_at" => "2026-12-01T14:00:03Z",
            "duration" => 0.612, "reason" => "slow",
            "spans" => [{ "kind" => "plugin", "name" => ":auth", "start" => 0.001, "duration" => 0.004 },
                        { "kind" => "sql", "name" => "SELECT * FROM products WHERE id = ?", "start" => 0.03,
                          "duration" => 0.014 }] }.merge(changes)
        end

        def self.runtime(changes = {})
          { "cpu" => 6.8, "memory" => 431_000_000, "memory_limit" => 1_073_741_824, "cpu_limit" => 1.0,
            "memory_source" => "cgroup", "gc_count" => 41, "pool" => { "size" => 20, "in_use" => 8 },
            "dropped" => 0 }.merge(changes)
        end

        def self.streams(changes = {})
          { "open" => 2, "routes" => [stream_route] }.merge(changes)
        end

        def self.stream_route(changes = {})
          { "route" => "/ticks", "opened" => 2, "resumed" => 1, "events_sent" => 14, "serialization_failures" => 0,
            "write_failures" => 0, "overflows" => 0,
            "rejected" => { "max_connections" => 0, "max_per_client" => 0, "draining" => 0, "pubsub" => 0 },
            "closed" => { "end" => 1, "client" => 0, "max_duration" => 0, "shutdown" => 0, "overflow" => 0,
                          "error" => 0, "pubsub" => 0 },
            "duration" => { "count" => 1, "sum" => 0.52, "buckets" => buckets } }.merge(changes)
        end

        def self.jobs(changes = {})
          { "panel_actions" => true, "counts" => [job_count], "slots" => [job_slot],
            "snapshot" => job_snapshot }.merge(changes)
        end

        def self.job_count(changes = {})
          { "job" => "Pedidos::Jobs::SendReceipt", "queue" => "default", "completed" => 10, "failed" => 1,
            "retried" => 2, "discarded" => 0, "duration_ms" => 1234.5 }.merge(changes)
        end

        def self.job_slot(changes = {})
          { "queue" => "default", "slots" => 5, "busy" => 2 }.merge(changes)
        end

        def self.job_snapshot(changes = {})
          { "at" => "2026-12-01T14:00:08Z",
            "queues" => [{ "queue" => "default", "waiting" => 12, "oldest_seconds" => 40 }],
            "running" => { "total" => 1, "items" => [job_running] },
            "scheduled" => { "total" => 1, "items" => [job_scheduled] },
            "schedules" => [{ "job" => "Pedidos::Jobs::Cleanup", "expression" => "02:00", "next_at" => nil }],
            "failed" => { "total" => 1, "items" => [job_failed] },
            "batches" => { "total" => 1, "items" => [job_batch] } }.merge(changes)
        end

        def self.job_running(changes = {})
          { "id" => 1, "job" => "Pedidos::Jobs::SendReceipt", "queue" => "default", "params" => { "order" => 42 },
            "process" => "host:123", "started_at" => "2026-12-01T14:00:00Z", "attempt" => 1 }.merge(changes)
        end

        def self.job_scheduled(changes = {})
          { "id" => 2, "job" => "Pedidos::Jobs::SendReceipt", "queue" => "default", "params" => {},
            "run_at" => "2026-12-01T14:05:00Z", "attempt" => 2, "kind" => "retry" }.merge(changes)
        end

        def self.job_failed(changes = {})
          { "id" => 3, "job" => "Pedidos::Jobs::SendReceipt", "queue" => "default", "params" => {}, "attempts" => 3,
            "finished_at" => "2026-12-01T13:59:00Z", "error_class" => "Boto::Orm::ConnectionError", "error_code" => nil,
            "error_location" => "jobs/send_receipt.rb:12", "batch" => false }.merge(changes)
        end

        def self.job_batch(changes = {})
          { "id" => 9, "job" => "Pedidos::Jobs::Import", "params" => {}, "status" => "running", "run" => 1,
            "started_at" => "2026-12-01T13:58:00Z", "finished_at" => nil,
            "steps" => [{ "name" => "read", "status" => "done", "read" => 10, "filtered" => 1, "skipped" => 0,
                          "written" => 9, "retries" => 0, "started_at" => "2026-12-01T13:58:00Z",
                          "finished_at" => nil, "error_class" => nil }] }.merge(changes)
        end

        def self.buckets
          [10, 40, 50, 15, 3, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0]
        end
      end
    end
  end
end
