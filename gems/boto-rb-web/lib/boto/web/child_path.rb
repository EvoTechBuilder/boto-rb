# frozen_string_literal: true

module Boto
  module Web
    # Follows a component's path from the view through the templates: each segment ("selector:index")
    # must be a tag of the template above it, and its class comes from the registry only.
    class ChildPath
      def initialize(renderer:, registry:)
        @renderer = renderer
        @registry = registry
      end

      def class_at(view_class, path)
        path.reduce(view_class) { |parent, segment| child_class(parent, segment.rpartition(":").first) }
      end

      # The components the template of a class renders, one level down.
      def children_of(klass) = tag_names(klass).filter_map { @registry.component_for(_1) }

      # True when the class or a component under it, at any depth, subscribes: its page then needs the live stream.
      def live_below?(klass, seen = {})
        return false if seen.key?(klass)

        seen[klass] = true
        !klass.definition.channels_block.nil? || children_of(klass).any? { live_below?(_1, seen) }
      end

      private

      def child_class(parent, selector)
        klass = @registry.component_for(selector) if tag_names(parent).include?(selector)
        klass || raise(Snapshot::Invalid, "#{selector} is not a child of #{parent.name}")
      end

      def tag_names(klass) = names_in(@renderer.analysis(klass).tree)

      def names_in(nodes)
        nodes.flat_map do |node|
          case node
          when Compiler::Analysis::Markup then node.pieces.grep(Compiler::Directives::Tag).map(&:name)
          when Compiler::Template::If then node.branches.flat_map { names_in(_1.last) }
          when Compiler::Template::Each then names_in(node.children)
          else []
          end
        end
      end
    end
  end
end
