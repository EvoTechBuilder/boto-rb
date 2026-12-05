# frozen_string_literal: true

module Boto
  module Web
    # The minimal document around a page. The project's layouts (src/views/_layouts) replace it in a later step.
    module Layout
      BOOT_PATH = "/boto-web/boot.js"
      CSRF_META = '<meta name="csrf-token" content="%<token>s">'
      TEMPLATE = '<!DOCTYPE html><html><head><meta charset="utf-8"><title>%<title>s</title>%<csrf>s' \
                 '<script type="module" src="%<boot>s"></script></head><body>%<body>s</body></html>'

      module_function

      # script_name: the mount prefix of the app (the gateway's), so the boot script loads under it.
      def page(body, title:, script_name: "", csrf_token: nil)
        format(TEMPLATE, title: Html.escape(title), csrf: csrf(csrf_token),
                         boot: Html.escape(script_name) + BOOT_PATH, body: body)
      end

      def csrf(token)
        token ? format(CSRF_META, token: Html.escape(token)) : ""
      end
    end
  end
end
