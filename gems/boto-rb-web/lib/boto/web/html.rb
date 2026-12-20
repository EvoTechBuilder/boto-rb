# frozen_string_literal: true

require "bigdecimal"
require "erb"
require "json"

module Boto
  module Web
    # The HTML the server writes. Each attribute helper returns the text with its leading space, or "" to omit it.
    module Html
      URL_ATTRIBUTES = %w[href src action formaction poster xlink:href].freeze
      UNSAFE_URL = /\A(?:javascript|vbscript|data):/i
      IMAGE_DATA_URL = %r{\Adata:image/}i
      LOCALS_ENTITIES = { "'" => "&#39;", "&" => "&amp;", "<" => "&lt;", ">" => "&gt;" }.freeze

      module_function

      # A decimal is written in fixed notation (12.5), as the browser's R.str writes it.
      def escape(value) = ERB::Util.html_escape(text(value))

      def text(value) = value.is_a?(BigDecimal) ? value.to_s("F") : value.to_s

      def attrs(*parts) = parts.join

      def bool_attr(name, value) = value ? " #{name}" : ""

      def attr(name, value)
        return "" if value.nil? || value == false
        return "" if URL_ATTRIBUTES.include?(name) && unsafe_url?(name, value)

        %( #{name}="#{escape(value)}")
      end

      # The pairs are [class name, on?]; the static text keeps its own classes.
      def class_attr(static, pairs)
        classes = [static, *pairs.filter_map { |name, on| name if on }].compact.flat_map { it.to_s.split }
        classes.empty? ? "" : %( class="#{escape(classes.join(' '))}")
      end

      # The pairs are [property, value]; nil and false leave a declaration out.
      def style_attr(static, pairs)
        declarations = [static&.strip, *pairs.reject do |_, value|
          value.nil? || value == false
        end.map { "#{_1}: #{text(_2)};" }]
        declarations = declarations.compact.reject(&:empty?).map { it.end_with?(";") ? it : "#{it};" }
        declarations.empty? ? "" : %( style="#{escape(declarations.join(' '))}")
      end

      # The block locals of a handler, for the browser: JSON in a single-quoted attribute.
      def locals_attr(locals)
        return "" if locals.empty?

        json = JSON.generate(plain(locals.transform_keys(&:to_s)))
        %( data-locals='#{json.gsub(/['&<>]/, LOCALS_ENTITIES)}')
      end

      # The browser drops control characters and spaces before reading the scheme ("\u0001javascript:" runs).
      # data:image/ is only allowed in src.
      def unsafe_url?(name, value)
        url = value.to_s.gsub(/[\x00-\x20]/, "")
        url.match?(UNSAFE_URL) && !(name == "src" && url.match?(IMAGE_DATA_URL))
      end

      def plain(value)
        case value
        when BigDecimal then value.to_s("F")
        when Array then value.map { plain(it) }
        when Hash then value.transform_values { plain(it) }
        else value.class.respond_to?(:serialize) ? plain(value.class.serialize(value)) : value
        end
      end
    end
  end
end
