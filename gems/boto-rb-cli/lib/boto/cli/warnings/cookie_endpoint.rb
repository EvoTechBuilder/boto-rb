# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # The cookie facts of one endpoint class, read from its Prism node without loading the code: the names its
      # `cookie` calls read, the names its `sets_cookie` calls write (with same_site), its verb, and the
      # get_cookie/set_cookie/delete_cookie calls with a literal name. A dynamic name is left out: it is not checkable.
      class CookieEndpoint < Data.define(:file, :verb, :verb_line, :reads, :writes, :usages)
        VERBS = %i[get post put patch delete query].freeze
        UNSAFE_VERBS = %i[post put patch delete].freeze
        READ_CALL = :cookie
        WRITE_CALL = :sets_cookie
        USAGE_CALLS = %i[get_cookie set_cookie delete_cookie].freeze
        GET_CALL = :get_cookie
        SAME_SITE = "same_site"
        Usage = Data.define(:call, :name, :line)

        # file: the path relative to the project, as the messages show it.
        def self.from(class_node, file:)
          calls = ViewSource.calls(class_node)
          verb_call = calls.find { own?(_1, VERBS) }
          new(file: file, verb: verb_call&.name, verb_line: verb_call&.location&.start_line,
              reads: reads(calls), writes: writes(calls), usages: usages(calls))
        end

        def self.own?(call, names) = call.receiver.nil? && names.include?(call.name)

        def self.reads(calls)
          calls.select { own?(_1, [READ_CALL]) }.flat_map { literal_names(_1) }.uniq.freeze
        end

        def self.writes(calls)
          calls.select { own?(_1, [WRITE_CALL]) }.filter_map do |call|
            name = name_of(call)
            [name, same_site(call)] if name
          end.to_h.freeze
        end

        def self.usages(calls)
          calls.select { own?(_1, USAGE_CALLS) }.filter_map do |call|
            name = name_of(call)
            Usage.new(call: call.name, name: name, line: call.location.start_line) if name
          end.freeze
        end

        # Every literal argument (cookie :a, :b); the first one for the calls that take a single name.
        def self.literal_names(call) = arguments(call).filter_map { literal(_1) }

        def self.name_of(call) = literal(arguments(call).first)

        def self.arguments(call) = call.arguments&.arguments || []

        def self.literal(node)
          node.unescaped if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
        end

        def self.same_site(call)
          pair = keyword_pairs(call).find { _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == SAME_SITE }
          literal(pair.value) if pair
        end

        def self.keyword_pairs(call)
          arguments(call).grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocNode)
        end

        def unsafe? = UNSAFE_VERBS.include?(verb)
      end
    end
  end
end
