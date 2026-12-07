# frozen_string_literal: true

module Cerberus
  # The empty state inside a registry card: an optional icon, a title, a hint
  # (the block) and an optional action. See docs/components.md.
  class EmptyStateComponent < ViewComponent::Base
    renders_one :action

    # @param icon [String, nil] the Font Awesome classes after `fa-solid`, such
    #   as 'fa-user' or 'fa-arrows-rotate fa-spin'
    # @param title [String, nil] the bold line
    # @param icon_class [String, nil] an extra class on the icon
    def initialize(icon: nil, title: nil, icon_class: nil)
      @icon = icon
      @title = title
      @icon_class = icon_class
      super()
    end

    attr_reader :title

    def icon_classes
      ['fa-solid', @icon, 'admin-registry__empty-icon', @icon_class].compact.join(' ')
    end

    def icon?
      @icon.present?
    end

    # Not content?, which is true for any block: a block that only sets the
    # action captures whitespace, and present? reads that as blank.
    def hint?
      content.present?
    end

    # The last text line takes the gap above the action; any other line sits
    # tight to the one below it.
    def title_margin
      return 'mb-1' if hint?

      action? ? 'mb-3' : 'mb-0'
    end

    def hint_margin
      action? ? 'mb-3' : 'mb-0'
    end
  end
end
