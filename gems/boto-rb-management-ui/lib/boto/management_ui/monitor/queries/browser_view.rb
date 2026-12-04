# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The pages of a spa over a period: views, vitals by route, and the charts. Rows are the "page" series, one
        # per route, metric and minute, and the "views" metric counts the page views.
        class BrowserView
          VIEWS = "views"
          SUMMARY_VITALS = %w[LCP INP CLS].freeze
          CHART_VITALS = %w[LCP INP].freeze

          def initialize(period:, from:, to:, rows:, errors:)
            @period = period
            @from = from
            @to = to
            @rows = rows
            @errors = errors
          end

          def call
            { "period" => @period.name, "summary" => summary, "routes" => routes, "charts" => charts }
          end

          private

          def summary
            metrics = metrics_of(@rows)
            views = views_of(metrics)
            { "views" => views, "views_per_second" => views / @period.seconds.to_f, "error_rate" => error_rate(views),
              "vitals" => vitals(metrics, SUMMARY_VITALS) }
          end

          # Share of the views that had a JS error, at most 1: an error can happen without a view.
          def error_rate(views)
            return if views.zero?

            [@errors.sum { |error| error["count"] } / views.to_f, 1.0].min
          end

          def routes
            @rows.group_by { |row| row["route"] }
                 .map { |route, rows| route_entry(route, metrics_of(rows)) }
                 .sort_by { |entry| [-entry["views"], entry["route"]] }
          end

          def route_entry(route, metrics)
            { "route" => route, "views" => views_of(metrics), "vitals" => vitals(metrics, Vitals::METRICS) }
          end

          def charts
            step = @period.step
            buckets = Charts.new(step: step, from: @from, to: @to)
            starts = buckets.bucket_starts
            by_start = @rows.group_by { |row| buckets.bucket_of(row["minute"]) }
            metrics = starts.to_h { |start| [start, metrics_of(by_start.fetch(start, []))] }
            { "step" => step, "views" => views_points(starts, metrics, step) }
              .merge(CHART_VITALS.to_h { |metric| [metric.downcase, vital_points(starts, metrics, metric)] })
          end

          def views_points(starts, metrics, step)
            starts.map { |start| { "at" => at(start), "per_second" => views_of(metrics[start]) / step.to_f } }
          end

          def vital_points(starts, metrics, metric)
            starts.map do |start|
              { "at" => at(start), "p75" => Vitals.entry(metric, metrics[start].fetch(metric, Points.empty))["p75"] }
            end
          end

          def vitals(metrics, names)
            names.to_h { |metric| [metric, Vitals.entry(metric, metrics.fetch(metric, Points.empty))] }
          end

          def metrics_of(rows)
            Points.group(rows) { |row| row["metric"] }
          end

          def views_of(metrics)
            metrics.fetch(VIEWS, Points.empty)["count"]
          end

          def at(start)
            Queries.iso(Time.at(start))
          end
        end
      end
    end
  end
end
