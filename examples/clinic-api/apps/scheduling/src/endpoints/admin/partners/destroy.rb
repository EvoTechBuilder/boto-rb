# frozen_string_literal: true

class Scheduling::Admin::Partners::Destroy < Boto::Endpoint
  delete "/admin/partners/:id"
  authenticate :admin
  param :id, Integer
  returns Scheduling::PartnerSchema

  def call(id:)
    result = Scheduling::Partners::Revoke.call({ id:, now: Time.now })
    return result.value if result.success?

    Scheduling::Errors::PartnerFailure.raise_for(result.failure)
  end
end
