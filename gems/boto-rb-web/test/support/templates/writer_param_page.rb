# frozen_string_literal: true

# Fixture: the endpoint of WriterParamPage.
class WriterParamApi < Boto::Endpoint
  get "/writer/params/:id"
  param :id, Integer

  def call = {}
end

# Fixture: a view whose template reads its param like an input.
class WriterParamPage < Boto::View
  self.endpoint = WriterParamApi
end
