# frozen_string_literal: true

# Entry point: bundle exec ruby run.rb --profile micro|concurrency|scalability|sustained|all [options]
require_relative "lib/orm_bench"

OrmBench::Runner.new(OrmBench::Options.parse(ARGV)).run
