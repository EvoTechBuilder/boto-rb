# frozen_string_literal: true

module Boto
  module Web
    # What a layout's boto_head writes: the runtime's CSS, the project's CSS, the csrf meta when the project has
    # :csrf, and the boot script. script_name is the mount prefix of the app, so the files load under a gateway.
    module Head
      RUNTIME_CSS = "boto-web.css"
      BOOT_SCRIPT = "boot.js"

      module_function

      def html(script_name:, csrf_token: nil)
        base = "#{Html.escape(script_name)}/boto-web"
        [csrf(csrf_token), stylesheet("#{base}/#{RUNTIME_CSS}"), stylesheet("#{base}/#{Stylesheet::FILE}"),
         %(<script type="module" src="#{base}/#{BOOT_SCRIPT}"></script>)].join
      end

      def csrf(token) = token ? %(<meta name="csrf-token" content="#{Html.escape(token)}">) : ""

      def stylesheet(href) = %(<link rel="stylesheet" href="#{href}">)
    end
  end
end
