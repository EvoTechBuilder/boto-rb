# frozen_string_literal: true

module Boto
  module Web
    # Follows a component's path from the view through the templates: each segment ("selector:index")
    # must be a tag of the template above it, and its class comes from the registry only. A path that starts with
    # LAYOUT goes through the tags of the view's layout instead, so a component of the layout is reached the same way.
    class ChildPath
      LAYOUT = "_layout"

      def initialize(renderer:, registry:, layouts:)
        @renderer = renderer
        @registry = registry
        @layouts = layouts
      end

      def class_at(view_class, path)
        return walk(view_class, path) unless path.first == LAYOUT

        walk(layout_class(view_class, path[1]), path.drop(2))
      end

      # The components the template of a class renders, one level down; a view's layout counts too.
      def children_of(klass) = (tag_names(klass) + layout_names(klass)).filter_map { @registry.component_for(_1) }

      # True when the class or a component under it, at any depth, subscribes: its page then needs the live stream.
      def live_below?(klass, seen = {})
        return false if seen.key?(klass)

        seen[klass] = true
        !klass.definition.channels_block.nil? || children_of(klass).any? { live_below?(_1, seen) }
      end

      private

      def walk(start, segments)
        segments.reduce(start) { |parent, segment| child_class(parent, segment.rpartition(":").first) }
      end

      def child_class(parent, selector)
        klass = @registry.component_for(selector) if tag_names(parent).include?(selector)
        klass || raise(Snapshot::Invalid, "#{selector} is not a child of #{parent.name}")
      end

      def layout_class(view_class, segment)
        selector = segment.to_s.rpartition(":").first
        klass = @registry.component_for(selector) if layout_names(view_class).include?(selector)
        klass || raise(Snapshot::Invalid, "#{selector} is not in the layout of #{view_class.name}")
      end

      def tag_names(klass) = names_in(@renderer.analysis(klass).tree)

      # Only a view renders a layout; a component has none.
      def layout_names(klass)
        return [] unless klass < Boto::View

        @layouts.tag_names(klass.layout)
      end

      def names_in(nodes)
        nodes.flat_map do |node|
          case node
          when Compiler::Analysis::Markup then node.pieces.grep(Compiler::Directives::Tag).map(&:name)
          when Compiler::Template::If then node.branches.flat_map { names_in(_1.last) }
          when Compiler::Template::Each then names_in(node.children)
          # A child with content: the child itself, and the components the parent writes in its content.
          when Compiler::Analysis::ChildContent then [node.tag.name, *names_in(node.children)]
          else []
          end
        end
      end
    end
  end
end
