# frozen_string_literal: true

require "open3"

module Boto
  module CLI
    module Warnings
      # The master key must stay out of git, and the encrypted credentials must open with the local key.
      # Only warns; nothing here fails. Outside a git repository the key is not checked.
      class CredentialsKey
        KEY_FILE = Boto::Credentials::Store::KEY_RELATIVE_PATH
        ENCRYPTED_FILE = Boto::Credentials::Store::RELATIVE_PATH
        GIT = "git"
        EXPOSED_MESSAGE = "%<name>s: config/master.key is exposed to git (not ignored, or in the index); " \
                          "add *.key to .gitignore and run git rm --cached %<path>s"
        UNREADABLE_MESSAGE = "%<name>s: config/credentials.yml.enc could not be read with the local key (%<error>s)"

        def initialize(project:, root:, env:, runner: Open3.method(:capture2e))
          @project = project
          @root = root
          @env = env
          @runner = runner
        end

        def warnings = [exposed_key_warning, unreadable_credentials_warning].compact

        private

        def exposed_key_warning
          return unless File.file?(absolute(KEY_FILE)) && git_repository? && exposed_key?

          format(EXPOSED_MESSAGE, name: @project.name, path: project_path(KEY_FILE))
        end

        def exposed_key?
          !git_success?("check-ignore", "-q", project_path(KEY_FILE)) ||
            git_success?("ls-files", "--error-unmatch", project_path(KEY_FILE))
        end

        def unreadable_credentials_warning
          error = read_error
          format(UNREADABLE_MESSAGE, name: @project.name, error: error) if error
        end

        # The error of credentials that do not open with the local key; nil when they open or there is no key.
        def read_error
          return unless File.file?(absolute(ENCRYPTED_FILE))

          key = local_key
          return if key.nil?

          Boto::Credentials::Store.read(enc_path: absolute(ENCRYPTED_FILE), key: key)
          nil
        rescue Boto::Credentials::InvalidKey, Boto::Credentials::InvalidContent => error
          error.message
        end

        def local_key
          Boto::Credentials::KeySource.key(env: @env, path: absolute(KEY_FILE))
        end

        def git_repository? = git_success?("rev-parse", "--is-inside-work-tree")

        def git_success?(*args)
          _output, status = @runner.call(GIT, "-C", @root, *args)
          status.success?
        rescue Errno::ENOENT
          false # git is not installed: nothing to check
        end

        def absolute(relative) = File.join(@root, project_path(relative))

        def project_path(relative) = File.join(@project.path, relative)
      end
    end
  end
end
