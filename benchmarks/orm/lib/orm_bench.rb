# frozen_string_literal: true

# The ORM benchmark suite (benchmarks/orm). ORMs are not loaded here: each child requires only its own adapter.
require_relative "orm_bench/stats"
require_relative "orm_bench/probe"
require_relative "orm_bench/database"
require_relative "orm_bench/operations"
require_relative "orm_bench/workers"
require_relative "orm_bench/adapters/base"
require_relative "orm_bench/profiles/micro"
require_relative "orm_bench/profiles/load"
require_relative "orm_bench/child"
require_relative "orm_bench/options"
require_relative "orm_bench/environment"
require_relative "orm_bench/report"
require_relative "orm_bench/runner"
