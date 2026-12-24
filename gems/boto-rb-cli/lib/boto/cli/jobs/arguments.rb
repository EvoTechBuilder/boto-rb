# frozen_string_literal: true

module Boto
  module CLI
    module Jobs
      # Reads the words and options of `boto job` into what the subcommand needs. The project word is optional: when
      # the subcommand has one word more than it expects, the first word is the project.
      class Arguments
        Parsed = Data.define(:project, :job, :id, :params, :status, :job_filter, :limit, :again, :older_than)

        EXPECTED_WORDS = { "list" => 0, "status" => 1, "retry" => 1, "run" => 1, "prune" => 0 }.freeze
        OPTIONS_FOR = { "list" => %i[status job limit], "run" => %i[again], "prune" => %i[older_than] }.freeze
        OPTION_SWITCHES = { status: "--status", job: "--job", limit: "--limit", again: "--again",
                            older_than: "--older-than" }.freeze
        DEFAULT_LIMIT = 20
        DURATION = /\A(\d+)([dh])\z/
        SECONDS = { "d" => 86_400, "h" => 3_600 }.freeze
        ID_MESSAGE = "the job id must be a whole number"
        LIMIT_MESSAGE = "--limit must be a positive number"
        PARAM_MESSAGE = "params are written name=value"
        OLDER_THAN_MESSAGE = "--older-than takes days or hours, like 90d or 12h"
        PRUNE_NEEDS_MESSAGE = "prune needs --older-than, like --older-than 90d"

        def initialize(subcommand, words, options, usage:)
          @subcommand = subcommand
          @words = words
          @options = options
          @usage = usage
        end

        def parse
          refuse_foreign_options!
          pairs, plain = @words.partition { it.include?("=") }
          refuse_params! if @subcommand != "run" && pairs.any?
          project, rest = project_and_rest(plain)
          build(project, rest, pairs)
        end

        private

        def build(project, rest, pairs)
          job = rest.first if @subcommand == "run"
          Parsed.new(project:, job:, id: id_of(rest), params: params_of(pairs), status: @options[:status],
                     job_filter: @options[:job], limit: limit_of, again: @options.fetch(:again, false),
                     older_than: older_than_of)
        end

        def project_and_rest(plain)
          expected = EXPECTED_WORDS.fetch(@subcommand)
          return [plain.first, plain.drop(1)] if plain.size == expected + 1
          return [nil, plain] if plain.size == expected

          raise Error, @usage
        end

        def id_of(rest)
          return unless @subcommand == "status" || @subcommand == "retry"

          Integer(rest.first, exception: false) || raise(Error, ID_MESSAGE)
        end

        def params_of(pairs)
          pairs.each_with_object({}) do |pair, params|
            key, value = pair.split("=", 2)
            raise Error, PARAM_MESSAGE if key.empty?
            raise Error, "#{key} was given twice" if params.key?(key)

            params[key] = value
          end
        end

        def limit_of
          limit = @options.fetch(:limit, DEFAULT_LIMIT)
          raise Error, LIMIT_MESSAGE unless limit.positive?

          limit
        end

        def older_than_of
          return unless @subcommand == "prune"

          text = @options[:older_than] or raise Error, PRUNE_NEEDS_MESSAGE
          match = DURATION.match(text) or raise Error, OLDER_THAN_MESSAGE
          match[1].to_i * SECONDS.fetch(match[2])
        end

        def refuse_foreign_options!
          @options.each_key do |key|
            next if OPTIONS_FOR.fetch(@subcommand, []).include?(key)

            owner = OPTIONS_FOR.find { |_, keys| keys.include?(key) }&.first
            raise Error, "#{OPTION_SWITCHES.fetch(key)} only applies to #{owner || 'no subcommand'}"
          end
        end

        def refuse_params!
          raise Error, "#{@subcommand} takes no params"
        end
      end
    end
  end
end
