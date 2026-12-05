# frozen_string_literal: true

# Fixture: a view whose template reads its param like an input.
class WriterParamPage < Boto::PageEndpoint
  get "/writer/params/:id"
  param :id, Integer
end
