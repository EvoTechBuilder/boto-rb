# frozen_string_literal: true

# Builds a view for a test as the web builds it: the endpoint's params coerced, the states given, then the view mounts
# the endpoint's return. The view's endpoint must be attached (a registry does it at boot, a fixture sets it).
module ViewBuilder
  def build_view(view, value = nil, states: {}, **params)
    instance = view.new(view.params.call(path: params, query: {}, body: {}), states)
    instance.load(value)
    instance.clear_changes!
    instance
  end
end
