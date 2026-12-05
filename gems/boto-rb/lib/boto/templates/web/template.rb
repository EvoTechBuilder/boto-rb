# frozen_string_literal: true

Boto::Template.define :web do |t|
  t.folder "apps"
  t.http true
  t.web true
  t.summary "Server-rendered pages with stateful views, sessions and CSRF protection"
end
