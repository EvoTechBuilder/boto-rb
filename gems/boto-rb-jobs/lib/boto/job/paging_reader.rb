# frozen_string_literal: true

module Boto
  class Job
    # Reads a query page by page, keyed by the id of the last item delivered. The project writes `page`, ordered by id.
    class PagingReader < ItemReader
      DEFAULT_PAGE_SIZE = 500

      # Raised when a page has no id to page by, or when its ids do not go past the `after` it was asked for.
      class PageError < Jobs::Error; end

      class << self
        def page_size(size = nil)
          return @page_size || inherited_page_size if size.nil?
          raise ArgumentError, "page_size must be an Integer >= 1" unless size.is_a?(Integer) && size >= 1

          @page_size = size
        end

        private

        def inherited_page_size = superclass.respond_to?(:page_size) ? superclass.page_size : DEFAULT_PAGE_SIZE
      end

      def initialize(params)
        super
        reset(nil)
      end

      def open(checkpoint)
        reset(checkpoint&.fetch("after", nil))
      end

      def read
        fetch_page while @buffer.empty? && !@exhausted
        return nil if @buffer.empty?

        item = @buffer.shift
        @after = id_of(item)
        item
      end

      def checkpoint = { "after" => @after }

      def page(**) = must_implement(:page)

      private

      def reset(after)
        @after = after
        @buffer = []
        @exhausted = false
      end

      # A page shorter than the limit is the last one, so the next query is skipped.
      def fetch_page
        limit = self.class.page_size
        items = page(after: @after, limit:).to_a
        ensure_advance!(items)
        @buffer = items
        @exhausted = items.size < limit
      end

      def ensure_advance!(items)
        return if @after.nil? || items.empty?
        return if (id_of(items.last) <=> @after).to_i.positive?

        raise PageError, "#{self.class.name}: the page did not go past the id it was asked for; order page by id"
      end

      def id_of(item)
        id = item.is_a?(Hash) ? item[:id] : (item.id if item.respond_to?(:id))
        raise PageError, "#{self.class.name}: item has no id to page by" if id.nil?

        id
      end
    end
  end
end
