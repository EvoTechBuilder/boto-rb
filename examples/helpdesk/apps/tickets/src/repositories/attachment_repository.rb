# frozen_string_literal: true

class Tickets::AttachmentRepository < Boto::Repository
  entity Tickets::Attachment
  table :attachments
end
