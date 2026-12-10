# frozen_string_literal: true

class Scheduling::Admin::Partners::Create < Boto::Endpoint
  post "/admin/partners"
  authenticate :admin
  body Scheduling::PartnerInputSchema
  returns Scheduling::IssuedPartnerSchema

  def call(body:) = Scheduling::Partners::Issue.call(body.name).value
end
