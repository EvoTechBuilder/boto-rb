# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Works out verb, route and schemas of an endpoint, given explicitly or derived from the action in its name.
      class EndpointBuilder
        USAGE = "Usage: boto generate endpoint <project> <name> [<verb> <path>] [param:type ...] " \
                "[--body NAME] [--returns NAME] [--no-body] [--no-returns]"

        # fields: a callable that parses the param:type specs into fields, checking them against the project.
        # new_schemas: names of schemas the same run writes, so a returns to them is accepted before they exist.
        def initialize(project:, folder:, layout:, fields:, new_schemas: [])
          @project = project
          @folder = folder
          @layout = layout
          @fields = fields
          @new_schemas = new_schemas
          @notices = []
        end

        def build(name, args, options)
          return explicit(name, args, options) if explicit?(args)

          by_convention(name, args, options)
        end

        private

        def namespace = @project.namespace_name

        # The explicit form starts with the verb; a param:type spec always has a colon, a verb or a path never does.
        def explicit?(args) = args.any? && !args.first.include?(":")

        def explicit(name, args, options)
          verb, path, *specs = args
          raise Error, USAGE if path.nil?

          refuse_version_prefix!(name, path)

          build_endpoint(name, EndpointRoute.parse(verb, path), specs,
                         body: checked_schema("body", options[:body]),
                         returns: checked_schema("returns", options[:returns]))
        end

        # The vN folder already adds /vN to the route, so a path that repeats it would fail at boot.
        def refuse_version_prefix!(name, path)
          version = EndpointConvention.api_version(name)
          prefix = "/#{version}"
          return unless version && (path == prefix || path.start_with?("#{prefix}/"))

          raise Error, %(route #{path} already starts with #{prefix}; the #{version}/ folder adds it, ) +
                       %(declare #{path.delete_prefix(prefix).then { _1.empty? ? "/" : _1 }})
        end

        def by_convention(name, args, options)
          rule = EndpointConvention.for(name) || raise(Error, unknown_action(name))
          build_endpoint(name, EndpointRoute.parse(rule.verb, rule.path), args,
                         body: deduced_schema("body", rule.body, options[:body], options[:no_body], rule.api_version),
                         returns: deduced_schema("returns", rule.returns, options[:returns], options[:no_returns],
                                                 rule.api_version))
        end

        def build_endpoint(name, route, specs, body:, returns:)
          EndpointBlueprint.new(name: name, namespace: namespace, route: route, fields: @fields.call(specs),
                                body: body, returns: returns, auth: @folder.auth_enabled?, layout: @layout,
                                notices: @notices, id_type: id_type(name))
        end

        # A resource whose model has uuid ids gets uuid ids too: products/show -> models/product.rb.
        def id_type(name)
          model = resource_model(name)
          return EndpointBlueprint::INTEGER_PARAM_TYPE unless model && IdType.uuid?(@project.ids) &&
                                                              @folder.model?(model)

          EndpointBlueprint::UUID_PARAM_TYPE
        end

        def resource_model(name)
          segments = name.split("/")
          segments.size > 1 ? segments[-2].delete_suffix("s") : nil
        end

        # An explicit --body or --returns wins and must exist, as before: a typo is refused, not skipped.
        def checked_schema(option, value)
          return value if value.nil? || schema?(value)

          raise Error, "unknown schema \"#{schema_name(value)}\" for --#{option} " \
                       "(no #{schema_path(value)} in #{@project.name})"
        end

        # A deduced schema is kept only if its file exists; otherwise it is left out and the output says so.
        def deduced_schema(option, deduced, given, disabled, api_version)
          return checked_schema(option, given) if given
          return if disabled || deduced.nil?

          candidates = schema_candidates(deduced, api_version)
          found = candidates.find { schema?(_1) }
          return found if found

          @notices << %(skip --#{option} #{deduced} (no #{candidates.map { schema_path(_1) }.join(" or ")}))
          nil
        end

        # A versioned endpoint looks in its version folder first, then at the unversioned schema of the same name.
        def schema_candidates(deduced, api_version)
          return [deduced] unless api_version

          ["#{api_version}/#{deduced}", deduced]
        end

        def schema_path(value) = File.join(@layout.folder(:schemas), "#{schema_reference(value)}.rb")

        def schema?(value) = @new_schemas.include?(schema_name(value)) || @folder.schema?(schema_reference(value))

        def schema_reference(value)
          ConstantName.new(schema_name(value), namespace: namespace).with_suffix(FieldSpec::SCHEMA_SUFFIX).relative_path
        end

        def schema_name(value) = FieldSpec::LIST.match(value)&.[](1) || value

        def unknown_action(name)
          known = EndpointConvention::KNOWN_ACTIONS.join(", ")
          %(unknown action "#{name.split("/").last}" for #{name}; known actions: #{known}. ) +
            "Otherwise pass the verb and path: boto g endpoint #{@project.name} #{name} post /#{name}"
        end
      end
    end
  end
end
