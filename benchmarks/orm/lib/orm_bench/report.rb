# frozen_string_literal: true

require "json"

module OrmBench
  # report.json keeps everything the children measured; report.md is the readable comparison, in Portuguese like
  # the rest of benchmarks/results.
  class Report
    MISSING = "—"
    SAME = "≈"
    BASELINE = "boto"

    MICRO_METRICS = {
      "Objetos alocados por operação" => ->(op) { op.dig(:allocations, :objects_per_op) },
      "Bytes alocados por operação (ObjectSpace.memsize_of, GC desligado só nessa passada)" =>
        ->(op) { op.dig(:allocations, :bytes_per_op) },
      "Latência p50 / p95 / p99 (ms)" =>
        ->(op) { op.dig(:timing, :latency).then { "#{it[:p50]} / #{it[:p95]} / #{it[:p99]}" } },
      "Queries por operação (BEGIN/COMMIT contam)" => ->(op) { op[:queries_per_op] },
      "GC durante as rodadas: execuções / ms" =>
        ->(op) { op.dig(:timing, :gc_per_round).then { "#{it.sum { it[:count] }} / #{it.sum { it[:time_ms] }}" } },
      "Primeira chamada a frio (ms)" => ->(op) { op[:cold_ms] }
    }.freeze

    def initialize(environment:, options:, preparation:, runs:)
      @environment = environment
      @options = options
      @preparation = preparation
      @runs = runs
    end

    def write(folder)
      File.write(File.join(folder, "report.json"), JSON.pretty_generate(data))
      File.write(File.join(folder, "report.md"), markdown)
      warn "[orm-bench] relatórios em #{folder}"
    end

    def data
      { generated_at: Time.now.utc.iso8601, environment: @environment, options: @options.except(:url),
        preparation: @preparation, runs: @runs }
    end

    def markdown
      [header, *@options[:profiles].map { send(:"#{it}_section") }, notes_section].compact.join("\n\n") << "\n"
    end

    private

    def orms = @options[:orms]
    def runs_of(profile) = @runs.select { it[:profile] == profile }
    def run_for(runs, orm) = runs.find { it[:orm] == orm }

    def header
      env = @environment
      lines = ["# Benchmark de ORMs: boto-rb-data, Sequel e ActiveRecord", "",
               "- Ruby: `#{env[:ruby]}` (YJIT nos filhos: #{yjit_summary})",
               "- Sistema: #{env[:os]}; CPU: #{env[:cpu]} (#{env[:cores]} núcleos); memória: " \
               "#{(env[:memory_bytes] / (1024.0**3)).round(1)} GiB",
               "- PostgreSQL: #{env[:postgres].map { |key, value| "#{key}=#{value}" }.join(', ')}",
               "- Gems: #{env[:gems].map { |name, version| "#{name} #{version || 'ausente'}" }.join(', ')}",
               "- Pool: #{@options[:pool]} conexões por ORM; concorrência: #{@options[:concurrency]}",
               "- Micro: #{@options[:iterations]} chamadas por passada, #{@options[:warmup]} de aquecimento, " \
               "#{@options[:rounds]} rodadas; bytes medidos em #{@options[:bytes_sample]} chamadas",
               "- Preparação do banco (fora das medições): " \
               "#{@preparation.map { "#{it[:dataset]} linhas em #{it[:seed_seconds]} s" }.join('; ')}"]
      lines.join("\n")
    end

    def yjit_summary = @runs.map { it[:yjit] }.uniq.map { it ? "ligado" : "desligado" }.join("/")

    def table(title, head, rows)
      ["### #{title}", "", "| #{head.join(' | ')} |", "|#{' --- |' * head.size}",
       *rows.map { "| #{it.join(' | ')} |" }].join("\n")
    end

    def micro_section
      runs = runs_of("micro")
      return nil if runs.empty?

      ["## Perfil A: microbenchmark (#{runs.first[:config][:dataset]} linhas)", connection_table(runs),
       *micro_tables(runs), materialization_table(runs)].compact.join("\n\n")
    end

    def connection_table(runs)
      rows = orms.map do |orm|
        connection = run_for(runs, orm)&.dig(:connection) || {}
        [orm, connection[:setup_ms], connection[:first_query_ms], connection[:warm_query_ms]].map { it || MISSING }
      end
      table("Conexão (ms): setup, primeira query (abre a conexão), query com a conexão aberta",
            %w[ORM setup primeira aquecida], rows)
    end

    def micro_tables(runs)
      operations = micro_operations(runs)
      tables = MICRO_METRICS.map do |title, metric|
        table(title, ["operação", *orms], operations.map { |name| [name, *orms.map { cell(runs, it, name, &metric) }] })
      end
      tables.insert(3, throughput_table(runs, operations))
    end

    def micro_operations(runs) = runs.flat_map { it.dig(:result, :operations)&.map { it[:operation] } || [] }.uniq

    def operation(runs, orm, name) = run_for(runs, orm)&.dig(:result, :operations)&.find { it[:operation] == name }

    def cell(runs, orm, name)
      run = run_for(runs, orm)
      return "erro: #{run[:error]}" if run&.dig(:error)

      op = operation(runs, orm, name)
      op ? yield(op) : MISSING
    end

    # SAME marks a result whose round range overlaps the boto-rb-data one: the difference is inside the noise.
    def throughput_table(runs, operations)
      rows = operations.map do |name|
        base = operation(runs, BASELINE, name)&.dig(:timing, :throughput)
        [name, *orms.map { |orm| cell(runs, orm, name) { throughput_cell(it.dig(:timing, :throughput), base, orm) } }]
      end
      table("Throughput (ops/s, mediana das rodadas, CV%; #{SAME} = faixas de rodadas se sobrepõem às do boto)",
            ["operação", *orms], rows)
    end

    def throughput_cell(throughput, base, orm)
      mark = orm != BASELINE && base && Stats.overlap?(throughput, base) ? " #{SAME}" : ""
      "#{throughput[:median].round} (#{throughput[:cv_percent]}%)#{mark}"
    end

    def materialization_table(runs)
      stages = runs.flat_map { it.dig(:result, :materialization) || [] }.map { it[:stage] }.uniq
      return nil if stages.empty?

      rows = stages.map do |stage|
        [stage, *orms.map do |orm|
          found = run_for(runs, orm)&.dig(:result, :materialization)&.find { it[:stage] == stage }
          found ? "#{found.dig(:allocations, :objects_per_op)} obj · #{found.dig(:timing, :latency, :p50)} ms" : MISSING
        end]
      end
      table("Materialização de where_100 (objetos/op · p50); driver = pg sem conversão, igual para todos",
            ["etapa", *orms], rows)
    end

    def scalability_section
      runs = runs_of("scalability")
      return nil if runs.empty?

      rows = runs.group_by { it[:config][:dataset] }.flat_map do |size, group|
        micro_operations(group).map do |name|
          [size, name, *orms.map { |orm| cell(group, orm, name) { scalability_cell(it) } }]
        end
      end
      ["## Perfil C: escalabilidade",
       table("p50 / p99 (ms) · objetos/op por tamanho do dataset", ["linhas", "operação", *orms], rows)].join("\n\n")
    end

    def scalability_cell(operation)
      latency = operation.dig(:timing, :latency)
      "#{latency[:p50]} / #{latency[:p99]} · #{operation.dig(:allocations, :objects_per_op)}"
    end

    def concurrency_section
      runs = runs_of("concurrency")
      return nil if runs.empty?

      rows = runs.group_by { it[:config].values_at(:mix, :workers) }.map do |(mix, workers), group|
        [mix, workers, *orms.map { |orm| load_cell(run_for(group, orm)) }]
      end
      ["## Perfil B: carga concorrente (#{@options[:concurrency]}, pool #{@options[:pool]})",
       table("ops/s · p50 / p99 / p99.9 / máx (ms) · ops por worker mín/mediana/máx · erros",
             ["mix", "workers", *orms], rows)].join("\n\n")
    end

    def load_cell(run)
      return MISSING unless run
      return "erro: #{run[:error]}" if run[:error]

      result = run[:result]
      errors = result.dig(:errors, :counts).values.sum
      latency = result[:latency].values_at(:p50, :p99, :p999, :max).join(" / ")
      fairness = result[:ops_per_worker].values_at(:min, :median, :max).join("/")
      "#{result[:throughput].round} · #{latency} · #{fairness} · #{errors}"
    end

    def sustained_section
      runs = runs_of("sustained")
      return nil if runs.empty?

      summary = orms.filter_map { |orm| run_for(runs, orm) }.map { sustained_row(it) }
      ["## Perfil D: carga sustentada (#{runs.first[:config][:workers]} workers, mix mixed, " \
       "#{runs.first[:config][:duration]} s)",
       table("Resumo", ["ORM", "ops/s", "deriva do throughput %", "p99 primeira → última janela (ms)",
                        "RSS cresceu (KiB)", "RSS KiB/min", "erros"], summary),
       *runs.reject { it[:error] }.map { windows_table(it) }].join("\n\n")
    end

    def sustained_row(run)
      return [run[:orm], "erro: #{run[:error]}", *Array.new(5, MISSING)] if run[:error]

      result = run[:result]
      [run[:orm], result[:throughput].round, result[:throughput_drift_percent],
       "#{result[:p99_first_ms]} → #{result[:p99_last_ms]}", result[:rss_growth_kb], result[:rss_slope_kb_per_min],
       result.dig(:errors, :counts).values.sum]
    end

    def windows_table(run)
      rows = run.dig(:result, :windows).map do |window|
        [window[:at_s], window[:throughput].round, window.dig(:latency, :p50), window.dig(:latency, :p99),
         window[:rss_kb], window.dig(:gc, :count), window[:heap_live_slots], window[:errors].values.sum]
      end
      table("Janelas: #{run[:orm]}", ["s", "ops/s", "p50 ms", "p99 ms", "RSS KiB", "GCs", "slots vivos", "erros"], rows)
    end

    def notes_section
      notes = @runs.filter_map { it[:adapter] }.uniq { it[:implementation] }
      ["## O que cada adaptador faz", *notes.map { "- **#{it[:implementation]} #{it[:version]}**: #{it[:notes]}" }]
        .join("\n")
    end
  end
end
