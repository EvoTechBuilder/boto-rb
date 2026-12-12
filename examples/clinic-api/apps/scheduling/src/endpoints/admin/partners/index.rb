# frozen_string_literal: true

class Scheduling::Admin::Partners::Index < Boto::Endpoint
  repository :partner_repository
  get "/admin/partners"
  authenticate :admin
  returns [Scheduling::PartnerSchema]

  def call = partner_repository.all(order: :id)
end
