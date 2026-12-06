# frozen_string_literal: true

module Boto
  class App
    # One route a metric can be counted under: an endpoint, a page an extension adds, a raw route or a label an
    # extension declares (a web action). endpoint: the class, nil for :raw and :action.
    RouteLabel = Data.define(:verb, :route, :operation, :kind, :endpoint)
  end
end
