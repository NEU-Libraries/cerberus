# frozen_string_literal: true

module Cerberus
  # One row of the Audit History table. The action picks the row's modifier,
  # which sets the rail and chip tone; the cells come from AuditEventsHelper,
  # which the rights history and the ledger share. See docs/components.md.
  class AuditEventRowComponent < ViewComponent::Base
    with_collection_parameter :event

    # An action missing here renders as generic, with a humanised label.
    MODIFIERS = {
      'create'          => 'create',
      'update'          => 'update',
      # A lapse recorded by the nightly job rides the permissions change_type.
      'release_embargo' => 'update',
      'tombstone'       => 'tombstone',
      'restore'         => 'restore',
      'reparent'        => 'reparent',
      'link_member'     => 'link',
      'unlink_member'   => 'unlink'
    }.freeze

    def initialize(event:, resource_id:)
      @event = event
      @resource_id = resource_id
      super()
    end

    attr_reader :event, :resource_id

    def row_classes
      "audit-event audit-event--#{MODIFIERS.fetch(event['action'], 'generic')}"
    end
  end
end
