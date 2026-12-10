# frozen_string_literal: true

# The login page. The form posts natively to POST /login with the token the endpoint returned. The demo button fills
# the e-mail of a demo account, and only while the demo is on (the list is empty otherwise). The password is never a
# state: states travel in the snapshot, so the user types it (the demo password is shown on the page).
class Kitchen::Views::Login::Show < Boto::View
  # The CSRF token of the form, already in the page; named apart from the secrets the check looks for.
  state :authenticity, String, default: ""
  state :demo, [Kitchen::DemoAccessSchema], default: []
  state :email, String, default: ""

  def title = "Entrar"

  def mount(value)
    self.authenticity = value[:csrf_token]
    self.demo = value[:demo]
  end

  arg :role, String
  action def fill(role:)
    account = demo.find { _1.role == role } or return

    self.email = account.login
  end
end
