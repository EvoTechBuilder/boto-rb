# frozen_string_literal: true

module Boto
  module Web
    # The hooks of the UI kits, served under /boto-web/hooks/<kit>/<name>. One Hooks per kit, keyed by the kit's name,
    # so a kit's hook never shares a name with a project's hook.
    class KitHooks
      def initialize(kits:, reload: false)
        @hooks = kits.to_h { [_1.name.to_s, Hooks.new(directory: _1.hooks_root, reload:)] }
      end

      def call(env)
        params = env[Boto::App::PATH_PARAMS_KEY]
        hooks = @hooks[params.fetch(:kit)]
        hooks ? hooks.serve(params.fetch(:name)) : Hooks::NOT_FOUND
      end
    end
  end
end
