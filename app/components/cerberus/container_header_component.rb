# frozen_string_literal: true

module Cerberus
  # The heading plate of a Collection or Community page: thumbnail, title,
  # type, description, scoped search, and the Edit and Delete controls.
  # See docs/components.md.
  class ContainerHeaderComponent < ViewComponent::Base
    # The page's delete control. Each page gates it by its own rule.
    renders_one :delete

    # @param resource [#title, #description, #thumbnail, #thumbnail_2x, #id]
    # @param kind [String] 'Collection' or 'Community'
    # @param path [String] the page's own path, which the scoped search submits to
    # @param edit_path [String, nil] the edit page, or nil where the user may not edit
    # @param searchable [Boolean] whether to offer the scoped search
    def initialize(resource:, kind:, path:, edit_path:, searchable:)
      @resource = resource
      @kind = kind
      @path = path
      @edit_path = edit_path
      @searchable = searchable
      super()
    end

    attr_reader :resource, :kind, :path, :edit_path

    def searchable?
      @searchable
    end

    def search_label
      "Search this #{kind.downcase}"
    end

    def type_icon_classes
      "fa-solid #{helpers.document_type_icon(kind)} ps-2 pe-1"
    end

    def controls?
      helpers.user_signed_in? && (edit_path || delete?)
    end
  end
end
