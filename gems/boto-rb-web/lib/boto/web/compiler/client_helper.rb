# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # A client helper (`client def`) as the JavaScript arrow of the browser module. Its positional params are
      # locals of unknown type, and its body must be one expression of the subset: otherwise the boot refuses it.
      module ClientHelper
        module_function

        def compile(helper_module, name, helper_names)
          label = "#{helper_module.name || helper_module.inspect}##{name}"
          raise Error, "#{label} is not defined" unless helper_module.method_defined?(name)

          params = positional_params(helper_module, name, label)
          node = ComputedBody.of(helper_module, name) or raise Error, "#{label} must have one expression as its body"
          result = Expression.compile_node(node, scope(params, helper_names))
          raise Error, "#{label} runs on the server, so it has no browser code" if result.equal?(Expression::SERVER)

          "(#{params.join(", ")}) => #{result.js}"
        end

        def positional_params(helper_module, name, label)
          parameters = helper_module.instance_method(name).parameters
          return parameters.map(&:last) if parameters.all? { _1.first == :req }

          raise Error, "#{label} takes only positional arguments in the browser"
        end

        def scope(params, helper_names) = TypeScope.new(nil, locals: params.to_h { [_1, :any] }, helpers: helper_names)
      end
    end
  end
end
