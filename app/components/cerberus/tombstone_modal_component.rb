# frozen_string_literal: true

module Cerberus
  # The Delete link on a show page and the confirmation it opens. With a
  # cascade, a container that still holds items, the confirmation counts them,
  # says there is no one-step restore, and asks for the title. See
  # docs/components.md and docs/admin.md.
  class TombstoneModalComponent < ViewComponent::Base
    # @param id [String] the resource id, which scopes the DOM ids
    # @param kind [String] the noun: 'community', 'collection' or 'work'
    # @param path [String] the POST route that tombstones
    # @param choose_reason [Boolean] offer the removal reasons, rather than
    #   record the curator's discretion
    # @param cascade [TombstoneTargets, nil] what a container's delete removes
    # @param title [String, nil] the container's title, typed to confirm a cascade
    # @param trigger_class [String] the trigger link's class, matching its sibling Edit link
    def initialize(id:, kind:, path:, choose_reason:, cascade: nil, title: nil, trigger_class: 'px-3')
      @id = id
      @kind = kind
      @path = path
      @choose_reason = choose_reason
      @cascade = cascade
      @title = title
      @trigger_class = trigger_class
      super()
    end

    attr_reader :kind, :path, :cascade, :trigger_class

    def choose_reason?
      @choose_reason
    end

    def modal_id   = "tombstone-modal-#{@id}"
    def label_id   = "tombstone-label-#{@id}"
    def reason_id  = "tombstone-reason-#{@id}"
    def confirm_id = "tombstone-confirm-#{@id}"

    # Plain text: nobody types the markup a title carries.
    def expected_title
      helpers.plain_text(@title).squish
    end

    def confirmable?
      !cascade&.over_limit?
    end

    def form_data
      cascade ? { controller: 'confirm-title', 'confirm-title-expected-value': expected_title } : {}
    end
  end
end
