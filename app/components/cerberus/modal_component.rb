# frozen_string_literal: true

module Cerberus
  # A Bootstrap modal's shell: the faded dialog, its content box, and a header
  # with the title and a close button. The block supplies the .modal-body and
  # any .modal-footer, so a form can wrap both. See docs/components.md.
  class ModalComponent < ViewComponent::Base
    SIZES = %w[sm lg xl].freeze

    # @param id [String] the modal's DOM id; the title's id derives from it
    # @param title [String]
    # @param size [String, nil] 'sm', 'lg' or 'xl'
    # @param scrollable [Boolean] scroll the body rather than the page
    # @param content_class [String, nil] extra classes on .modal-content
    # @param lazy_url_key [String, Boolean, nil] wire lazy_modal_controller.js:
    #   the trigger's data key holding the URL, or true to load the frame once
    # @param html [Hash] extra attributes for the .modal element
    def initialize(id:, title:, size: nil, scrollable: false, content_class: nil, lazy_url_key: nil, html: {})
      raise ArgumentError, "size must be one of #{SIZES.join(', ')}" if size && SIZES.exclude?(size)

      @id = id
      @title = title
      @size = size
      @scrollable = scrollable
      @content_class = content_class
      @lazy_url_key = lazy_url_key
      @html = html
      super()
    end

    attr_reader :id, :title

    def label_id = "#{id}-label"

    def modal_attributes
      data = @html.fetch(:data, {})
      data = data.merge(controller: 'lazy-modal') if @lazy_url_key
      data = data.merge('lazy-modal-url-key-value' => @lazy_url_key) if @lazy_url_key.is_a?(String)
      @html.merge(id: id, class: 'modal fade', tabindex: '-1', 'aria-labelledby' => label_id, 'aria-hidden' => 'true',
                  data: data)
    end

    def dialog_classes
      ['modal-dialog modal-dialog-centered', ("modal-#{@size}" if @size),
       ('modal-dialog-scrollable' if @scrollable)].compact.join(' ')
    end

    def content_classes
      ['modal-content', @content_class].compact.join(' ')
    end
  end
end
