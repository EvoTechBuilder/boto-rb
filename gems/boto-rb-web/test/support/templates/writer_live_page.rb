# frozen_string_literal: true

# Fixture: the endpoint of WriterLivePage.
class WriterLiveApi < Boto::Endpoint
  get "/writer/live"

  def call = {}
end

# Fixture: a view that subscribes, so its module is live.
class WriterLivePage < Boto::View
  self.endpoint = WriterLiveApi

  subscribe { ["orders:1"] }
end
