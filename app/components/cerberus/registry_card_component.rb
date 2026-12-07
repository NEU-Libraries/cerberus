# frozen_string_literal: true

module Cerberus
  # The registry card shell: a head strip with an icon, a title, an optional
  # count and actions, over a body the block supplies. See docs/components.md.
  class RegistryCardComponent < ViewComponent::Base
    # Extra title content after the count, such as a name or an identifier chip.
    renders_one :meta
    # The muted line beside the title, such as the loader a load belongs to.
    renders_one :subtitle
    renders_one :actions

    ICON_STYLES = %w[fa-solid fa-regular fa-brands].freeze

    # @param icon [String, nil] Font Awesome classes; `fa-solid` unless they name a style
    # @param title [String, nil] the head's title; nil draws no head strip
    # @param count [String, Integer, nil] the muted count after the title
    # @param title_tag [Symbol] the title's element, :h1 where the card is the page
    # @param title_class [String, nil] extra classes on the title
    # @param html [Hash] attributes for the card's outer element
    def initialize(icon: nil, title: nil, count: nil, title_tag: :span, title_class: nil, html: {})
      @icon = icon
      @title = title
      @count = count
      @title_tag = title_tag
      @title_class = title_class
      @html = html
      super()
    end

    attr_reader :title, :count

    def card_attributes
      @html.merge(class: ['admin-registry', 'my-3', @html[:class]].compact.join(' '))
    end

    def icon_classes
      return @icon if @icon.split.intersect?(ICON_STYLES)

      "fa-solid #{@icon}"
    end

    def title_element(&)
      content_tag(@title_tag, class: ['admin-registry__title', @title_class].compact.join(' '), &)
    end

    def icon?
      @icon.present?
    end

    def count?
      !count.nil?
    end
  end
end
