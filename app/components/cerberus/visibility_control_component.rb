# frozen_string_literal: true

module Cerberus
  # The Public/Private control on the Work, Collection and Community forms and
  # the deposit metadata step. It offers only a choice the user can carry out.
  # Pages pass PermissionsForm#visibility_state. See docs/components.md.
  class VisibilityControlComponent < ViewComponent::Base
    # @param resource [String] 'work', 'collection' or 'community', for the copy
    # @param public [Boolean] whether the resource is public now
    # @param public_allowed [Boolean] false when the parent is private
    # @param narrowing_allowed [Boolean, nil] false when this user may not make it
    #   private; nil for a Work, which has nothing to cascade to
    # @param parent [Hash, nil] the private parent's 'klass' and 'title'
    # @param creating [Boolean] a create form, which has no request form below it yet
    def initialize(resource:, public:, public_allowed:, narrowing_allowed:, parent:, creating: false)
      @resource = resource
      @is_public = public
      @public_allowed = public_allowed
      @narrowing_allowed = narrowing_allowed
      @parent = parent
      @creating = creating
      super()
    end

    attr_reader :resource

    def public_now? = @is_public
    def creating? = @creating
    def community? = resource == 'community'

    # Private is withheld from a user who cannot carry the narrowing out. The
    # request form below is their route instead.
    def locked_public?
      @is_public && @narrowing_allowed == false
    end

    def choice?
      @public_allowed && !locked_public?
    end

    def parent_kind
      (@parent['klass'].presence || 'parent').downcase
    end

    def parent_title
      helpers.plain_text(@parent['title'])
    end
  end
end
