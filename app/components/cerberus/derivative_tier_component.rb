# frozen_string_literal: true

module Cerberus
  # One tier row in a Sentinel form's derivative ladder: the open option, the
  # Restrict option, and the group picker it reveals. The image ladder and the
  # independent-media list both render it. See docs/components.md.
  class DerivativeTierComponent < ViewComponent::Base
    # The image rungs run widest audience (small) to narrowest (original). The
    # notes are qualitative because pixel sizes are per Work, so a
    # collection-level default names the rung, not a number. The independent
    # tiers name the file type.
    META = {
      'small'           => { label: 'Small',         note: 'Lowest-resolution download' },
      'medium'          => { label: 'Medium',        note: 'Mid-resolution download' },
      'large'           => { label: 'Large',         note: 'Highest-resolution download' },
      'service'         => { label: 'Service',       note: 'Full-resolution deep-zoom' },
      'original'        => { label: 'Original',      note: 'Full-resolution source file' },
      'audio'           => { label: 'Audio',         note: 'Downloadable audio file' },
      'video'           => { label: 'Video',         note: 'Downloadable video file' },
      'pdf'             => { label: 'PDF',           note: 'Downloadable PDF file' },
      'archive'         => { label: 'Archives',      note: 'Zip and tar files' },
      'spreadsheet'     => { label: 'Spreadsheets',  note: 'Excel files' },
      'structured_text' => { label: 'Data files',    note: 'CSV, TSV, XML and JSON' },
      'presentation'    => { label: 'Presentations', note: 'PowerPoint files' },
      'text'            => { label: 'Documents',     note: 'Word, EPUB and plain text' },
      'generic'         => { label: 'Other files',   note: 'Any file type not listed above' }
    }.freeze

    # @param tier [String] a Sentinel::TIERS key
    # @param sentinel [Sentinel, nil] the policy being edited
    # @param groups [Array<Array(String, String)>] the registry, as [id, name]
    # @param open_label [String] what the unrestricted option inherits from,
    #   which differs by host: the collection, or each Work on a Set
    def initialize(tier:, sentinel:, groups:, open_label:)
      @tier = tier
      @sentinel = sentinel
      @groups = groups
      @open_label = open_label
      super()
    end

    attr_reader :tier, :groups, :open_label

    def label = META.fetch(tier)[:label]
    def note = META.fetch(tier)[:note]

    # A public or absent tier shows as Public. An explicit group list, the
    # empty "restricted to nobody" list included, shows as Restricted.
    def restricted?
      !public_policy?
    end

    def restricted_groups
      public_policy? ? [] : Array(policy)
    end

    # A stored group the registry no longer names still renders, hidden field
    # and all, or saving would drop it. It falls back to its raw identifier.
    def group_label(group_id)
      group_labels.fetch(group_id, group_id)
    end

    private

      def policy
        @sentinel&.policy&.dig(tier)
      end

      def public_policy?
        policy.nil? || policy == ['public']
      end

      def group_labels
        @group_labels ||= groups.to_h
      end
  end
end
