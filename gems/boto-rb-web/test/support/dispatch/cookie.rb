# frozen_string_literal: true

# Fixture: a page whose mount reads the request, to prove the dispatcher hands the call's env to the page.
class DispatchCookie < Boto::PageEndpoint
  get "/cookie"

  state :currency, String, default: "BRL"

  def mount
    self.currency = request.cookies.fetch("currency", "BRL")
  end
end
