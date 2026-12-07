# frozen_string_literal: true

module Cerberus
  # A chip: a span in a chip class of its own, holding a decorative icon and a
  # label (the block), and optionally a link that clears it.
  # See docs/components.md.
  class ChipComponent < ViewComponent::Base
    renders_one :clear

    # @param css_class [String] the chip's own class, which decides its look
    # @param icon [String] the Font Awesome classes after `fa-solid`
    # @param icon_class [String, nil] spacing for a chip without a CSS gap
    def initialize(css_class:, icon:, icon_class: nil)
      @css_class = css_class
      @icon = icon
      @icon_class = icon_class
      super()
    end

    attr_reader :css_class

    def icon_classes
      ['fa-solid', @icon, @icon_class].compact.join(' ')
    end
  end
end
