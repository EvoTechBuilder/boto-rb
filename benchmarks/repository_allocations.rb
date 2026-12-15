# frozen_string_literal: true

require "boto"
require "boto/database"
require_relative "support/database"

# Alocacoes e tempo por chamada do Boto::Repository (boto-rb-data), sem servidor HTTP.
# Linha de base do Sequel em results/2026-12-11-sequel-baseline.md; hoje roda sobre a camada Boto::Orm da boto-rb-data (proposta 0071).
module BenchRepositoryAllocations
  REQUEST_COUNT = 2_000
  WARMUP_COUNT = 200
  ROW_COUNT = 1_000
  GROUP_COUNT = 50
  WHERE_ROW_COUNT = 20
  MICROSECONDS = 1_000_000
  GROUP_NAMES = Array.new(GROUP_COUNT) { "group #{it}" }.freeze
  HEADER = "| operação | alocações/chamada | µs/chamada |"
  SEPARATOR = "| --- | --- | --- |"

  Account = Data.define(:id, :name, :created_at)
  Measurement = Data.define(:label, :allocations, :microseconds)

  # Sem o plugin :database: a conexao e registrada e o Repository preparado direto, como em benchmarks/apps/boto/db_repository.ru.
  class AccountRepository < Boto::Repository
    entity Account
    table :accounts
  end

  def self.setup(pool = BenchDatabase.connect)
    pool.ddl.create_table(:accounts) do
      primary_key(:id)
      column(:name, "text", null: false)
      column(:created_at, "timestamp", null: false)
    end
    Boto::Database::Connections.register(self, pool)
    AccountRepository.prepare!(pool)
    pool.transaction { ROW_COUNT.times { AccountRepository.create(name: GROUP_NAMES[it % GROUP_COUNT]) } }
  end

  def self.measurements
    [
      measure("find(id)") { |index| AccountRepository.find((index % ROW_COUNT) + 1) },
      measure("where(...) com #{WHERE_ROW_COUNT} linhas") { |index| AccountRepository.where(name: group_name(index)) },
      measure("create(...)") { |index| AccountRepository.create(name: group_name(index)) }
    ]
  end

  def self.group_name(index) = GROUP_NAMES[index % GROUP_COUNT]

  def self.measure(label, &)
    calls(WARMUP_COUNT, &)
    before = GC.stat(:total_allocated_objects)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    calls(REQUEST_COUNT, &)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    allocated = GC.stat(:total_allocated_objects) - before
    Measurement.new(label, (allocated.to_f / REQUEST_COUNT).round(2), (elapsed * MICROSECONDS / REQUEST_COUNT).round(2))
  end

  def self.calls(count)
    count.times { yield it }
  end

  def self.format_table(measurements)
    rows = measurements.map { "| #{it.label} | #{it.allocations} | #{it.microseconds} |" }
    [HEADER, SEPARATOR, *rows].join("\n")
  end

  def self.run
    setup
    unless AccountRepository.where(name: GROUP_NAMES[0]).size == WHERE_ROW_COUNT
      raise "where(...) devolveu linhas diferentes de #{WHERE_ROW_COUNT}"
    end

    puts format_table(measurements)
  end
end

BenchRepositoryAllocations.run if __FILE__ == $PROGRAM_NAME
