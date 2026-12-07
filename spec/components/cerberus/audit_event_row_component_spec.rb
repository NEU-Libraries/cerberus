# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::AuditEventRowComponent, type: :component do
  # A bare <tr> is dropped by an HTML parser outside a table, so the row is
  # read back inside one.
  def render_row(**attrs)
    render_inline(described_class.new(event: event(**attrs), resource_id: 'abc12345'))
    Capybara.string("<table><tbody>#{rendered_content}</tbody></table>")
  end

  def event(action:, change_type: nil, payload: nil, actor: '000000002', on_behalf_of: nil)
    { 'action'            => action,
      'change_type'       => change_type,
      'payload'           => payload,
      'actor_nuid'        => actor,
      'occurred_at'       => '2026-05-26T12:34:56Z',
      'on_behalf_of_nuid' => on_behalf_of }
  end

  describe 'the action tone and label' do
    {
      'create'        => %w[create Created fa-circle-plus],
      'update'        => %w[update Updated fa-pen],
      'tombstone'     => %w[tombstone Suppressed fa-trash-can],
      'restore'       => %w[restore Restored fa-rotate-left],
      'reparent'      => %w[reparent Reparented fa-sitemap],
      'link_member'   => %w[link Linked fa-link],
      'unlink_member' => %w[unlink Unlinked fa-link-slash]
    }.each do |action, (modifier, label, icon)|
      it "gives #{action} its own tone row, label and icon" do
        row = render_row(action: action)

        expect(row).to have_css("tr.audit-event.audit-event--#{modifier} .audit-event__action-label", text: label)
        expect(row).to have_css(".audit-event--#{modifier} .audit-event__action-icon.#{icon}")
      end
    end

    it 'falls back to the generic tone and a humanised label for an unknown action' do
      row = render_row(action: 'mystery_action')

      expect(row).to have_css('tr.audit-event.audit-event--generic .audit-event__action-label', text: 'Mystery action')
    end
  end

  it 'renders the timestamp split into date and time, with the full ISO in title' do
    row = render_row(action: 'create')

    expect(row).to have_css('.audit-event__when[title="2026-05-26T12:34:56Z"]')
    expect(row).to have_css('.audit-event__when-date', text: '2026-05-26')
    expect(row).to have_css('.audit-event__when-time', text: '08:34 EDT')
  end

  it 'shows a muted em-dash in the Detail column for an event with no change_type or payload' do
    row = render_row(action: 'update')

    expect(row).to have_no_css('.audit-event__change-type')
    expect(row).to have_css('.audit-event__detail-cell .audit-event__detail-empty', text: '—')
  end

  # "Who did this" answered as `000000003` is only an answer to a reader who
  # can read NUIDs. The name leads; the chip keeps the identifier available.
  describe 'the actor' do
    it 'shows the name above the NUID chip' do
      allow(NuidResolver).to receive(:name_for).with('000000002').and_return('Doe, Jane')
      row = render_row(action: 'create')

      expect(row).to have_css('.audit-event__actor', text: 'Doe, Jane')
      expect(row).to have_css('.audit-event__nuid', text: '000000002')
    end

    it 'falls back to the bare chip when the NUID has no directory entry' do
      allow(NuidResolver).to receive(:name_for).and_return(nil)
      row = render_row(action: 'create', actor: '000000000')

      expect(row).to have_no_css('.audit-event__actor')
      expect(row).to have_css('.audit-event__nuid', text: '000000000')
    end

    # The resolver echoes the NUID back for the anonymous and system
    # principals rather than returning nil, which printed the digits twice.
    it 'does not print the NUID as its own name when the resolver echoes it' do
      allow(NuidResolver).to receive(:name_for).with('000000099').and_return('000000099')
      row = render_row(action: 'create', actor: '000000099')

      expect(row).to have_no_css('.audit-event__actor')
      expect(row).to have_css('.audit-event__nuid', text: '000000099', count: 1)
    end

    it 'stacks a muted "for <target>" beneath the actor when acting on behalf of someone' do
      row = render_row(action: 'create', actor: '000000004', on_behalf_of: '000000007')

      expect(row).to have_css('.audit-event__who .audit-event__nuid', text: '000000004')
      expect(row).to have_css('.audit-event__on-behalf', text: 'for')
      expect(row).to have_css('.audit-event__on-behalf .audit-event__nuid', text: '000000007')
    end

    it 'renders just the actor pill in the common case, with no on-behalf line' do
      row = render_row(action: 'create', actor: '000000004')

      expect(row).to have_css('.audit-event__nuid', text: '000000004')
      expect(row).to have_no_css('.audit-event__on-behalf')
      expect(row).to have_no_css('.audit-event__nuid--empty')
    end
  end

  describe 'structural-relationship verbs' do
    it 'summarises the move target in the Detail column' do
      row = render_row(action: 'reparent', change_type: 'structural', payload: { 'to' => 'col987', 'from' => 'col111' })
      expect(row).to have_css('.audit-event__detail-summary', text: 'moved to col987')
    end

    it 'summarises the link and unlink collection in the Detail column' do
      expect(render_row(action: 'link_member', change_type: 'structural', payload: { 'collection' => 'col456' }))
        .to have_css('.audit-event__detail-summary', text: 'to col456')
      expect(render_row(action: 'unlink_member', change_type: 'structural', payload: { 'collection' => 'col456' }))
        .to have_css('.audit-event__detail-summary', text: 'from col456')
    end
  end

  describe 'a lapsed embargo recorded by the nightly job' do
    let(:row) do
      render_row(action: 'release_embargo', change_type: 'permissions', payload: { 'release_date' => '2026-05-26' })
    end

    it 'renders "Embargo released" on the permissions tone, not the generic fallback' do
      expect(row).to have_css('.audit-event--update .audit-event__action-label', text: 'Embargo released')
      expect(row).to have_css('.audit-event__action-icon.fa-lock-open')
      expect(row).to have_no_css('tr.audit-event--generic')
    end

    # The row carries no before/after snapshot, so there is no diff to open.
    it 'offers no View link and no payload summary' do
      expect(row).to have_css('.audit-event__change-type', text: 'Permissions')
      expect(row).to have_no_link('View')
      expect(row).to have_no_css('.audit-event__detail-summary')
    end
  end

  describe 'the Detail column on update rows' do
    it 'labels a metadata update "Metadata" and lists the changed fields, in the Detail cell' do
      row = render_row(action: 'update', change_type: 'metadata', payload: { 'fields' => %w[title description] })

      expect(row).to have_css('.audit-event__detail-cell .audit-event__change-type', text: 'Metadata')
      expect(row).to have_css('.audit-event__detail-cell .audit-event__detail-summary', text: 'title, description')
    end

    it 'labels a permissions update "Permissions" (with the link-hook modifier) and diffs the ACL' do
      row = render_row(action: 'update', change_type: 'permissions',
                       payload: { 'before' => { 'read' => ['staff'] },
                                  'after'  => { 'read' => %w[staff public], 'edit' => ['editors'] } })

      expect(row).to have_css('.audit-event__change-type.audit-event__change-type--permissions', text: 'Permissions')
      expect(row).to have_css('.audit-event__detail-summary', text: 'read +public')
      expect(row).to have_css('.audit-event__detail-summary', text: 'edit +editors')
    end

    it 'names the surface a full MODS upload came from' do
      row = render_row(action: 'update', change_type: 'metadata', payload: { 'source' => 'mods', 'origin' => 'metadata_form' })
      expect(row).to have_css('.audit-event__detail-summary', text: 'MODS document · via Metadata form')
    end

    # Programmatic MODS writes send no origin, and neither did any write made
    # before the field existed — those rows keep their original label.
    it 'labels a MODS upload with no origin as the bare document' do
      row = render_row(action: 'update', change_type: 'metadata', payload: { 'source' => 'mods' })

      expect(row).to have_css('.audit-event__detail-summary', text: 'MODS document')
      expect(row).to have_no_css('.audit-event__detail-summary', text: 'via')
    end

    it 'humanises an unknown change_type rather than dropping it' do
      row = render_row(action: 'update', change_type: 'provenance')
      expect(row).to have_css('.audit-event__change-type', text: 'Provenance')
    end
  end
end
