# frozen_string_literal: true

require_relative "content_page"

# Fixture: a view whose each puts its variable in the content of a component.
class ContentList < Boto::View
  self.endpoint = ContentPageApi

  state :names, [String], default: %w[a b]
end
