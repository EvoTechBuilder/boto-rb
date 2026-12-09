# frozen_string_literal: true

module Boto
  module Web
    # Raised by ProjectAssets#path when no file of the asset folder has the name asked for.
    class MissingAssetError < StandardError; end
  end
end
