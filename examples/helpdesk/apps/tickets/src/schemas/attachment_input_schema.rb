# frozen_string_literal: true

# The file is checked by its bytes (types) and by its size (max, in bytes). Only the metadata is kept.
class Tickets::AttachmentInputSchema < Boto::Schema
  field :file, Boto::FormFile, types: %w[image/png image/jpeg application/pdf], max: 2 * 1024 * 1024
end
