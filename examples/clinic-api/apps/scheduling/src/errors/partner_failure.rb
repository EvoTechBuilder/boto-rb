# frozen_string_literal: true

# Maps the failure codes of the partner operations to the HTTP errors the admin endpoints answer with.
class Scheduling::Errors::PartnerFailure
  def self.raise_for(failure)
    raise error_for(failure)
  end

  def self.error_for(failure)
    return Boto::Error::NotFound.new(failure.message) if failure.code == :partner_not_found

    Boto::Error::Unprocessable.new([{ param: "id", message: failure.message }])
  end

  private_class_method :error_for
end
