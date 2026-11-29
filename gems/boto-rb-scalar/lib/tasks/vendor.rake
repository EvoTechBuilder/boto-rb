# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "net/http"
require "rubygems/package"
require "stringio"
require "zlib"

# Downloads @scalar/api-reference from the npm registry into vendor/scalar, keeping only the browser bundle.
module ScalarVendor
  HOST = "registry.npmjs.org"
  PACKAGE = "@scalar%2fapi-reference"
  VERSION_PATTERN = /\A\d+\.\d+\.\d+\z/
  FILES = %w[dist/browser/standalone.js package.json].freeze
  # The npm package ships no LICENSE file: the notice is written from its package.json, which must say MIT.
  LICENSE_NAME = "MIT"
  DIR = File.expand_path("../../vendor/scalar", __dir__)
  MAX_REDIRECTS = 3

  module_function

  def update(version)
    raise ArgumentError, "versão inválida: #{version.inspect}" unless version.match?(VERSION_PATTERN)

    dist = JSON.parse(get(URI("https://#{HOST}/#{PACKAGE}/#{version}"))).fetch("dist")
    tarball = get(URI(dist.fetch("tarball")))
    verify_integrity!(tarball, dist.fetch("integrity"))
    contents = extract(tarball)
    write({ "dist/browser/standalone.js" => contents.fetch("dist/browser/standalone.js"),
            "LICENSE" => license_notice(JSON.parse(contents.fetch("package.json"))) }, version)
  end

  # Only https to the npm registry is allowed, including on redirects.
  def get(uri, redirects = MAX_REDIRECTS)
    raise "host não permitido: #{uri}" unless uri.scheme == "https" && uri.host == HOST

    response = Net::HTTP.get_response(uri)
    case response
    when Net::HTTPSuccess then response.body
    when Net::HTTPRedirection then follow(uri, response, redirects)
    else raise "HTTP #{response.code} em #{uri}"
    end
  end

  def follow(uri, response, redirects)
    raise "redirects demais em #{uri}" unless redirects.positive?

    get(URI.join(uri, response["location"]), redirects - 1)
  end

  def verify_integrity!(body, integrity)
    expected = "sha512-#{Digest::SHA512.base64digest(body)}"
    raise "integridade divergente: esperado #{integrity}, obtido #{expected}" unless integrity == expected
  end

  def extract(tarball)
    contents = {}
    Zlib::GzipReader.wrap(StringIO.new(tarball)) do |gzip|
      Gem::Package::TarReader.new(gzip).each do |entry|
        name = entry.full_name.delete_prefix("package/")
        contents[name] = entry.read if entry.file? && FILES.include?(name)
      end
    end
    missing = FILES - contents.keys
    raise "faltando no tarball: #{missing.join(", ")}" unless missing.empty?

    contents
  end

  def license_notice(package)
    raise "licença inesperada: #{package["license"].inspect}" unless package["license"] == LICENSE_NAME

    <<~TEXT
      #{package.fetch("name")} #{package.fetch("version")}, #{package.fetch("homepage")}

      MIT License

      Copyright (c) #{package.fetch("author")}

      Permission is hereby granted, free of charge, to any person obtaining a copy
      of this software and associated documentation files (the "Software"), to deal
      in the Software without restriction, including without limitation the rights
      to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
      copies of the Software, and to permit persons to whom the Software is
      furnished to do so, subject to the following conditions:

      The above copyright notice and this permission notice shall be included in all
      copies or substantial portions of the Software.

      THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
      IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
      FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
      AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
      LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
      OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
      SOFTWARE.
    TEXT
  end

  def write(contents, version)
    FileUtils.mkdir_p(DIR)
    contents.each { |name, body| File.binwrite(File.join(DIR, File.basename(name)), body) }
    File.write(File.join(DIR, "VERSION"), "#{version}\n")
  end
end

namespace :vendor do
  desc "Baixa @scalar/api-reference VERSION do npm para vendor/scalar (confere sha512)"
  task :update, [:version] do |_task, args|
    raise ArgumentError, "uso: rake \"vendor:update[VERSION]\"" unless args[:version]

    ScalarVendor.update(args[:version])
  end
end
