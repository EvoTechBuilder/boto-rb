# frozen_string_literal: true

require "prism"

module Boto
  module CLI
    module Warnings
      # Reads one Ruby file with Prism, without running it: the job classes it declares (a class whose superclass is
      # Boto::Job) and the receivers of perform_later, as in `X.perform_later` or `X.set(wait: 5).perform_later`.
      class JobVisitor < Prism::Visitor
        JOB_BASE = %w[Boto Job].freeze
        ENQUEUE = :perform_later
        SEPARATOR = "::"
        Declaration = Data.define(:name, :path, :line)
        Enqueue = Data.define(:constant, :path, :line)

        attr_reader :declarations, :enqueues

        def self.read(source, path:)
          visitor = new(path)
          visitor.visit(Prism.parse(source).value)
          visitor
        end

        def initialize(path)
          super()
          @path = path
          @declarations = []
          @enqueues = []
          @namespace = nil
        end

        def visit_module_node(node)
          nested(node.constant_path) { visit(node.body) }
        end

        def visit_class_node(node)
          name = qualified(node.constant_path)
          record_declaration(name, node) if name && job_class?(node)
          nested(node.constant_path) { visit(node.body) }
        end

        def visit_call_node(node)
          record_enqueue(node) if node.name == ENQUEUE
          super
        end

        private

        def job_class?(node)
          node.superclass && Boto::Isolation::Scanner.segments(node.superclass) == JOB_BASE
        end

        def record_declaration(name, node)
          @declarations << Declaration.new(name: name, path: @path, line: node.location.start_line)
        end

        # A class inside a namespace is named under it; a constant path that is not a plain name names nothing here.
        def nested(constant_path)
          previous = @namespace
          @namespace = qualified(constant_path) || previous
          yield
        ensure
          @namespace = previous
        end

        def qualified(constant_path)
          segments = Boto::Isolation::Scanner.segments(constant_path)
          segments && [@namespace, *segments].compact.join(SEPARATOR)
        end

        def record_enqueue(node)
          segments = Boto::Isolation::Scanner.segments(job_receiver(node.receiver))
          return unless segments

          @enqueues << Enqueue.new(constant: segments.join(SEPARATOR), path: @path, line: node.location.start_line)
        end

        # The constant before the chain of calls such as set(wait: 5) that comes before perform_later.
        def job_receiver(node)
          node = node.receiver while node.is_a?(Prism::CallNode)
          node
        end
      end
    end
  end
end
