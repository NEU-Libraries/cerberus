# frozen_string_literal: true

module Cerberus
  # The group grant editor: a row per grant, a locked row for a grant the user
  # may not revoke, and an entry row. The host sets the group-permissions
  # Stimulus scope on a wrapper. See docs/components.md.
  class GroupPermissionsComponent < ViewComponent::Base
    # @param resource [String] the param key the rows submit under, such as 'work'
    # @param grants [Array<Permissions::GrantRow>] the committed grants
    # @param groups [Array<Array(String, String)>] the groups offered, as [id, name]
    # @param noun [String, nil] what the sentences name; defaults to the resource
    # @param heading [String, nil] nil omits the heading, for a host whose own
    #   legend already names the section
    def initialize(resource:, grants:, groups:, noun: nil, heading: 'Group Permissions')
      @resource = resource
      @grants = grants
      @groups = groups
      @noun = noun || resource.to_s.humanize(capitalize: false)
      @heading = heading
      super()
    end

    attr_reader :resource, :grants, :groups, :noun, :heading

    def any_locked?
      grants.any? { |grant| !grant.revocable? }
    end
  end
end
