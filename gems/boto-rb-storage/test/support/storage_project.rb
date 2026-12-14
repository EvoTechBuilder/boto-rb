# frozen_string_literal: true

require "fileutils"
require "rack/mock"
require "stringio"
require "tmpdir"

# A project folder copied from test/fixtures/catalogo (its storage.yml has two Disk services), the plugin built
# for it, and an App with the StorageUploads endpoints. Nothing here touches the network or the repository tree.
module StorageProject
  FIXTURE = File.expand_path("../fixtures/catalogo", __dir__)
  SECRET = ("s" * 32).freeze
  SECRET_ENV = { "BOTO_SECRET_KEY" => SECRET }.freeze
  PNG = File.join(FIXTURE, "sample.png")

  def copy_project(dir) = FileUtils.cp_r(File.join(FIXTURE, "."), dir)

  def plugin_for(dir, default: :local, env_name: "test", env: SECRET_ENV)
    Boto::Plugins::Storage.new(env_name:, project_dir: dir, env:, app_storage: default)
  end

  # Binds the namespace to a ProjectContext with this plugin, as the boot does, then starts an App over it.
  def start_app(plugin, namespace: StorageUploads)
    context = Boto::ProjectContext.new(name: namespace.name, env_name: "test", env: {}, plugins: [plugin])
    namespace.extend(Boto::ProjectApp::Namespace).bind_app(context)
    app = Boto::App.new(namespace:, env_name: "test", error_output: StringIO.new, plugins: [plugin])
    app.start
    app
  end

  # env carries the Rack keys of the request, such as SCRIPT_NAME for a request behind a gateway.
  def upload(app, env = {})
    image = Rack::Multipart::UploadedFile.new(PNG, "image/png")
    Rack::MockRequest.new(app).post("/images", { params: { image: } }.merge(env))
  end

  def png_bytes = File.binread(PNG)
end

module StorageUploads
  class Schema < Boto::Schema
    field :image, Boto::FormFile, types: %w[image/png]
  end

  # Stores the upload with the default service and answers its attachment and its signed URL.
  class Upload < Boto::Endpoint
    post "/images"
    body Schema

    def call(body:)
      attachment = storage.put(body.image, prefix: "products")
      { attachment: attachment.to_h, url: storage.url(attachment) }
    end
  end
end
