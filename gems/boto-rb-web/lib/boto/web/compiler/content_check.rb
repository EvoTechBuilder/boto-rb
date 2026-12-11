# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # Whether a component's template has <%= content %>. It reads the parse only, not the analysis,
      # so two components that use each other do not recurse.
      module ContentCheck
        module_function

        def accepted?(path) = contains?(Template.parse(File.read(path, encoding: "UTF-8"), path:))

        def contains?(nodes)
          nodes.any? do |node|
            case node
            when Template::Content then true
            when Template::If then node.branches.any? { |_condition, children| contains?(children) }
            when Template::Each then contains?(node.children)
            else false
            end
          end
        end
      end
    end
  end
end
