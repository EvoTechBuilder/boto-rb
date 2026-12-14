# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# Writes a project's config files under a temporary solution folder, for the storage checks.
module StorageConfigHelpers
  STORAGE_PATH = "apps/orders/config/storage.yml"
  LOCAL_DISK = <<~YAML
    local:
      service: Disk
      root: storage
  YAML
  AMAZON_S3 = <<~YAML
    amazon:
      service: S3
      access_key_id: <%= credentials.dig(:aws, :access_key_id) %>
      secret_access_key: <%= credentials.dig(:aws, :secret_access_key) %>
      bucket: shop
  YAML
  STORAGE_GEMFILE = %(source "https://rubygems.org"\ngem "boto-rb-storage"\n)
  CONFIG = Struct.new(:storage)

  def orders(template = :webapi) = Boto::Project.new(name: "orders", template: template, refs: [], line: 1)

  def solution_dir = Dir.mktmpdir

  def write(root, relative, content)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def services_in(root, project = orders, text = nil)
    write(root, File.join(project.path, Boto::CLI::StorageServices::RELATIVE_PATH), text) if text
    Boto::CLI::StorageServices.new(project: project, root: root, env: {})
  end
end
