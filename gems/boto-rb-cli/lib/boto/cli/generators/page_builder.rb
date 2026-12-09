# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Builds the page of `boto g view`. The route and params come from the endpoint, as they do for an endpoint; the
      # endpoint and its schema are written only when the endpoint does not exist yet.
      class PageBuilder
        PAGE_VERB = "get"
        PAGE_VERB_MESSAGE = "views are pages: only get routes (other verbs are endpoints, boto g endpoint)"

        # endpoint_exists: tells whether the project already has the endpoint of a name.
        def initialize(project:, folder:, layout:, fields:, endpoint_exists:)
          @project = project
          @folder = folder
          @layout = layout
          @fields = fields
          @endpoint_exists = endpoint_exists
        end

        def build(name, args, options)
          generated = !@endpoint_exists.call(name)
          endpoint = endpoint_builder(name, generated).build(name, args, endpoint_options(name, options, generated))
          raise Error, PAGE_VERB_MESSAGE unless endpoint.route.verb == PAGE_VERB

          PageBlueprint.new(view: ViewBlueprint.new(name: name, namespace: @project.namespace_name, layout: @layout),
                            layout: @layout, endpoint: (endpoint if generated), schema: (schema(name) if generated))
        end

        private

        # A new endpoint returns its own schema, which is written with it; the schema is named like the page.
        def endpoint_builder(name, generated)
          EndpointBuilder.new(project: @project, folder: @folder, layout: @layout, fields: @fields,
                              new_schemas: generated ? [name] : [])
        end

        def endpoint_options(name, options, generated)
          generated ? options.merge(returns: name) : options
        end

        def schema(name)
          Blueprint.new("schema", name: name, fields: [], namespace: @project.namespace_name, layout: @layout)
        end
      end
    end
  end
end
