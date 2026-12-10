# frozen_string_literal: true

class Scheduling::Admin::Partners::Index < Boto::Endpoint
  get "/admin/partners"
  authenticate :admin
  returns [Scheduling::PartnerSchema]

  def call = Scheduling::PartnerRepository.all(order: :id)
end
