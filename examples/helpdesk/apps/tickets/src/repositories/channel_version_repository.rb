# frozen_string_literal: true

# The event counter of each channel. A version only grows, so a subscriber can resume after the last id it saw.
class Tickets::ChannelVersionRepository < Boto::Repository
  entity Tickets::ChannelVersion
  table :channel_versions

  # Called inside the transaction of the change, so the version commits with it; the event is published after the
  # commit. The UPDATE is one statement, so two writers of a channel get different versions.
  def next_version(name)
    ensure_row(name)
    versions = query.where(name:)
    versions.update(version: versions[:version] + 1)
    current(name)
  end

  def current(name) = find_by(:name, name)&.version || 0

  private

  def ensure_row(name)
    create(name:, version: 0) unless find_by(:name, name)
  rescue Boto::Repository::UniqueViolation
    nil
  end
end
