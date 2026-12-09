# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Boto
  module CLI
    module Commands
      class Credentials < Command
        SUMMARY = "Edit or show the encrypted credentials of a project"
        USAGE = "Usage: boto credentials <edit|show> [project]"
        POSITION = 17
        EDIT = "edit"
        SHOW = "show"
        SUBCOMMANDS = [EDIT, SHOW].freeze
        TEMP_NAME = "credentials.yml"
        TEMP_MODE = 0o600
        DEFAULT_RUNNER = ->(*command) { Kernel.system(*command) }
        TEMPLATE = <<~YAML
          # Credentials of %<project>s. Top-level keys named after an environment
          # (development, test, production or a folder in config/environments/)
          # apply only there; the others apply everywhere.
          #
          # aws:
          #   access_key_id: ...
          #
          # production:
          #   secret_key: ...
        YAML
        KEY_CREATED_MESSAGE = "Created %<project>s/config/master.key. Keep it out of git (it is in .gitignore) " \
                              "and give it to deploys as BOTO_MASTER_KEY."
        SAVED_MESSAGE = "Saved %<path>s"
        NO_CHANGES_MESSAGE = "No changes"
        NOT_SAVED_MESSAGE = "Not saved: fix the YAML and run boto credentials edit again"
        DECLINED_MESSAGE = "Not saved"
        ASK_AGAIN_MESSAGE = "Edit again? [Y/n] "
        YES_ANSWERS = ["", "y", "yes"].freeze
        NO_FILE_MESSAGE = "%<project>s has no config/credentials.yml.enc (run boto credentials edit %<project>s)"
        MISSING_KEY_MESSAGE = "%<project>s: config/credentials.yml.enc needs BOTO_MASTER_KEY or config/master.key"

        def initialize(argv, out:, err:, cwd:, env: ENV, invoked_from: nil, process_runner: DEFAULT_RUNNER,
                       input: $stdin)
          super(argv, out: out, err: err, cwd: cwd, env: env, invoked_from: invoked_from)
          @process_runner = process_runner
          @input = input
        end

        def call
          subcommand, explicit, *extra = argv
          raise Error, USAGE unless SUBCOMMANDS.include?(subcommand) && extra.empty?

          plan = solution
          name = project_name(plan, explicit)
          dir = File.join(cwd, plan.project(name).path)
          subcommand == EDIT ? edit(name, dir) : show(name, dir)
        end

        private

        attr_reader :process_runner, :input

        def project_name(plan, explicit)
          name = explicit || default_project
          raise Error, USAGE unless name

          verify_project(plan, name, explicit: explicit)
          name
        end

        def verify_project(plan, name, explicit:)
          plan.project(name)
        rescue KeyError
          raise Error, self.class.unknown_project_message(name, explicit: explicit)
        end

        def edit(name, dir)
          enc_path = encrypted_path(dir)
          exists = File.file?(enc_path)
          key = key_for_edit(name, dir, exists)
          original = exists ? decrypt(enc_path, key) : format(TEMPLATE, project: name)
          # The temporary file lives only in a fresh 0600 tmpdir, removed even when the editor or the save fails.
          Dir.mktmpdir do |tmp|
            path = File.join(tmp, TEMP_NAME)
            File.open(path, "w", TEMP_MODE) { |file| file.write(original) }
            edit_until_saved(name, enc_path, key, path, original: original, exists: exists)
          end
        end

        # On invalid YAML the same temporary file is reopened, so the text the user wrote is still there.
        def edit_until_saved(name, enc_path, key, path, original:, exists:)
          loop do
            editor.edit(path)
            text = File.read(path)
            return no_changes if exists && text == original
            return saved(name, enc_path) if save(enc_path, key, text)
            return give_up(NOT_SAVED_MESSAGE) unless input.tty?
            return give_up(DECLINED_MESSAGE) unless ask_again?
          end
        end

        def ask_again?
          err.print ASK_AGAIN_MESSAGE
          answer = input.gets
          return false unless answer

          YES_ANSWERS.include?(answer.strip.downcase)
        end

        def give_up(message)
          err.puts message
          FAILURE
        end

        def saved(name, enc_path)
          out.puts format(SAVED_MESSAGE, path: File.join(name, ::Boto::Credentials::Store::RELATIVE_PATH))
          SUCCESS
        end

        # Without a key there is nothing to decrypt the existing file with, so a new key would only hide the error.
        def key_for_edit(name, dir, exists)
          master = master_key(dir)
          key = master.fetch
          return key if key
          raise Error, format(MISSING_KEY_MESSAGE, project: name) if exists

          created = master.create
          out.puts format(KEY_CREATED_MESSAGE, project: name)
          created
        end

        def show(name, dir)
          enc_path = encrypted_path(dir)
          raise Error, format(NO_FILE_MESSAGE, project: name) unless File.file?(enc_path)

          key = master_key(dir).fetch
          raise Error, format(MISSING_KEY_MESSAGE, project: name) unless key

          out.puts decrypt(enc_path, key)
          SUCCESS
        end

        def no_changes
          out.puts NO_CHANGES_MESSAGE
          SUCCESS
        end

        def save(enc_path, key, text)
          ::Boto::Credentials::Store.write(enc_path: enc_path, key: key, yaml_text: text)
          true
        rescue ::Boto::Credentials::InvalidContent => error
          err.puts error.message
          false
        end

        def decrypt(enc_path, key) = ::Boto::Credentials::Cipher.decrypt(File.read(enc_path), key)

        def encrypted_path(dir) = File.join(dir, ::Boto::Credentials::Store::RELATIVE_PATH)

        def master_key(dir) = CLI::Credentials::MasterKey.new(dir, env: env, env_name: env_name)

        def editor = CLI::Credentials::Editor.new(env: env, process_runner: process_runner)

        def env_name = env.fetch(Run::ENV_VARIABLE, Run::DEFAULT_ENV)
      end
    end
  end
end
