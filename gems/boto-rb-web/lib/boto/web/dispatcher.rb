# frozen_string_literal: true

module Boto
  module Web
    # Runs one request of the protocol over the snapshots. It knows nothing of Rack, so the tests call it directly.
    # Every class it instantiates comes from the registry, never from a name the browser sent.
    class Dispatcher
      class UnknownAction < Boto::Error::BadRequest; end

      def initialize(snapshot:, renderer:, registry:, route_labels: RouteLabels::NONE, error_output: $stderr)
        @snapshot = snapshot
        @renderer = renderer
        @route_labels = route_labels
        @error_output = error_output
        @views = ViewLoader.new(snapshot:, registry:)
        @children = ChildPath.new(renderer:, registry:)
      end

      # The env is the request of this call: the page reads it (cookies, session); the invoker runs the endpoints of a
      # view's action and keeps the browser, whose commands the action's answer carries. None of them is kept here.
      def call(envelope, env: PageEndpoint::EMPTY_ENV, invoker: nil)
        return mount(envelope, env, invoker) if envelope["kind"] == "mount"

        view, component = load_targets(envelope, env, invoker)
        instance = component || view
        blocks = run(instance, envelope, env)
        body = Protocol.result(
          view: @snapshot.dump(view), component: component && @snapshot.dump(component),
          states: states_of(instance), events: events_of(instance), blocks:, browser: commands_of(invoker)
        )
        [200, body]
      rescue *Failure::HANDLED => error
        Failure.response(error)
      end

      private

      # A request without an invoker (a mount, a child) has no browser to answer with: no commands.
      def commands_of(invoker) = invoker ? invoker.commands : Browser::NO_QUEUED

      def load_targets(envelope, env, invoker)
        return [page(envelope, env, invoker:, changed: envelope["changed"]), nil] if envelope["path"].empty?

        view = page(envelope, env, invoker:)
        [view, load_component(view, envelope, invoker)]
      end

      # Only the page gets the request (env); a view gets the invoker, and so do its children: only a source runs with it.
      def page(envelope, env, invoker: nil, changed: {})
        view = @views.call(envelope["view"], changed:, invoker:)
        view.is_a?(Boto::View) ? view.attach_invoker(invoker) : view.attach_request(env)
      end

      def load_component(view, envelope, invoker)
        klass = @children.class_at(view.class, envelope["path"])
        @snapshot.load(envelope["component"], component: klass, changed: envelope["changed"],
                                              inputs: refresh_inputs(envelope), invoker:).attach_invoker(invoker)
      end

      # Only a child's refresh carries inputs: they are coerced by the input types before the refresh runs.
      def refresh_inputs(envelope)
        envelope["kind"] == "refresh" ? envelope.fetch("inputs", {}) : {}
      end

      # The server renders a child the browser just added: its snapshot is new, so only the page and the path are read.
      def mount(envelope, env, invoker)
        view = page(envelope, env, invoker:)
        klass = @children.class_at(view.class, envelope["path"])
        label_route(env, klass, :mount)
        segment = envelope["path"].last
        html = @renderer.render_child(klass, inputs: mount_inputs(klass, envelope["inputs"]), invoker:,
                                             tag: segment.rpartition(":").first, path: segment, attrs: "")
        [200, Protocol.mounted(html)]
      end

      # A missing required input is the browser's fault, so it is a 422 here, not the ArgumentError of build.
      def mount_inputs(klass, given)
        inputs = Snapshot::Inputs.coerce(klass, given)
        missing = klass.definition.inputs.values.select { _1.required && inputs[_1.name].nil? }
        raise Snapshot::InvalidInput.new(missing.map { { path: _1.name.to_s, message: "is missing" } }) if missing.any?

        inputs
      end

      def run(instance, envelope, env)
        return render_block(instance, envelope["block"], env) if envelope["kind"] == "block"

        envelope["kind"] == "action" ? invoke(instance, envelope, env) : refresh(instance, env)
        changed_blocks(instance, envelope["changed"])
      end

      # A source that fails on a refresh keeps the component's state and logs the error; the view's refresh raises it.
      def refresh(instance, env)
        label_route(env, instance.class, :refresh)
        instance.refresh
      rescue Boto::Error => error
        raise unless instance.class.definition.source

        @error_output.puts "#{instance.class.name}: refresh kept its state, the source failed: #{error.message}"
        nil
      end

      # The label is written once the action is found, so a 422 on its args still names the action.
      def invoke(instance, envelope, env)
        method_name = action_name(instance.class, envelope["action"])
        label_route(env, instance.class, envelope["action"])
        instance.public_send(method_name, *event_arguments(instance.class, method_name, envelope),
                             **action_arguments(instance.class, method_name, envelope["args"]))
      end

      # An action declared `action def name(event)` gets the DOM event the browser sent, read as untrusted input.
      def event_arguments(klass, action, envelope)
        klass.definition.action_event?(action) ? [View::Event.from(envelope["event"])] : []
      end

      # The label is the one the table holds for the name the browser sent, which equals the declared action's name.
      def label_route(env, klass, key)
        label = @route_labels.for(klass, key)
        return if label.nil? || env.frozen?

        env[Boto::App::ROUTE_KEY] = label
      end

      def action_name(klass, name)
        klass.definition.actions.find { _1.to_s == name } or raise UnknownAction, "unknown action #{name}"
      end

      # Only the args the action declares are read from the browser: any other key is ignored, and no key becomes a Symbol.
      def action_arguments(klass, action, given)
        picked = klass.definition.action_args(action).keys.each_with_object({}) do |name, args|
          args[name] = given[name.to_s] if given.key?(name.to_s)
        end
        klass.coerce_args(action, picked)
      end

      def render_block(instance, id, env)
        raise Protocol::BadRequest, "unknown block #{id}" unless block_ids(instance).include?(id)

        label_route(env, instance.class, :block)
        { id => @renderer.render_block(instance, id) }
      end

      def block_ids(instance) = @renderer.analysis(instance.class).blocks.values.map(&:id)

      # Re-renders the server blocks whose deps cross a changed state.
      def changed_blocks(instance, browser_changed)
        names = dependency_names(instance, browser_changed)
        return {} if names.empty?

        @renderer.analysis(instance.class).blocks.values
                 .select { |block| block.deps.any? { names.include?(_1.to_s) } }
                 .to_h { |block| [block.id, @renderer.render_block(instance, block.id)] }
      end

      # When anything changed, the computeds count too: a block that reads one lists only its name, not the states behind it.
      def dependency_names(instance, browser_changed)
        changed = instance.changed_states.map(&:to_s) | browser_changed.keys
        return changed if changed.empty?

        changed | instance.class.definition.computeds.map(&:to_s)
      end

      def states_of(instance)
        definition = instance.class.definition
        instance.changed_states.to_h do |name|
          state = definition.states.fetch(name)
          value = instance.public_send(name)
          [name.to_s, value.nil? ? nil : state.type.dump(value)]
        end
      end

      def events_of(instance)
        instance.events.map { { "name" => _1[:name].to_s, "data" => _1[:data] } }
      end
    end
  end
end
