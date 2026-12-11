# frozen_string_literal: true

require_relative "content_page"

# Fixture: a view that uses <%= content %>, which only a component has.
class ContentInView < Boto::View
  self.endpoint = ContentPageApi
end
