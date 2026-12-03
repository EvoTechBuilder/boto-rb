# frozen_string_literal: true

module Boto
  class Boot
    # The apps a gateway mounts (its HTTP refs and its frontends) and the static site of a spa with config/plugins.rb.
    # project_dir and app are callables, so the boot keeps the caching and the paths.
    class Mounts
      def initialize(solution:, ports:, project_dir:, app:)
        @solution = solution
        @ports = ports
        @project_dir = project_dir
        @app = app
      end

      # Only gateway templates get services and frontends; the other apps are built exactly as before.
      def options_for(project, env_name)
        return {} unless Templates.mounts_refs?(project.template)

        project.refs.each { |ref| check_ref!(project, ref) }
        { services: mount_refs(project, env_name), frontends: frontend_urls(project) }
      end

      # A frontend with config/plugins.rb (spa of proposal 0041) is an app without endpoints: its dist/ answers the
      # paths no route claims. The check is the file, not the Gemfile, because older solutions have a spa without one.
      def site_options(project, context)
        return {} unless site?(project)

        dist = File.join(@project_dir.call(project.name), SITE_DIST_DIR)
        { fallback: StaticSite.new(dist, base: SITE_BASE, meta: site_meta(context)) }
      end

      private

      def site?(project)
        Templates.frontend?(project.template) && File.file?(File.join(@project_dir.call(project.name), PLUGINS_FILE))
      end

      def site_meta(context)
        telemetry = context.plugin(TELEMETRY_PLUGIN)
        telemetry.browser_meta(base: SITE_BASE) if telemetry.respond_to?(:browser_meta)
      end

      def mount_refs(project, env_name)
        project.refs.select { http_ref?(_1) }.to_h { |ref| [ref, @app.call(ref, env_name: env_name)] }
      end

      # A frontend without a port was not started by `boto run`, so it is left out instead of failing the boot.
      def frontend_urls(project)
        project.refs.select { frontend_ref?(_1) && @ports[_1] }.to_h { |ref| [ref, frontend_url(ref)] }
      end

      def frontend_url(ref) = "http://#{FRONTEND_HOST}:#{@ports.fetch(ref)}"

      def check_ref!(project, ref)
        return if http_ref?(ref) || frontend_ref?(ref)

        message = format(NOT_HTTP_REF_MESSAGE, template: project.template, name: project.name, ref: ref.inspect)
        raise App::BootError, message
      end

      def http_ref?(ref) = Templates.http?(template_of(ref))

      def frontend_ref?(ref) = Templates.frontend?(template_of(ref))

      def template_of(ref) = @solution.project(ref).template
    end
  end
end
