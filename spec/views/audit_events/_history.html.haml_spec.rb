# frozen_string_literal: true

require 'rails_helper'

# The card shell around the rows. Each row's content is
# spec/components/cerberus/audit_event_row_component_spec.rb.
describe 'audit_events/_history.html.haml' do
  let(:resource_id) { 'abc12345' }

  def render_with(can_read: true, events: [])
    allow(view).to receive(:can?).with(:read, :audit_event).and_return(can_read)
    allow(AtlasRb::Resource).to receive(:history)
      .with(resource_id, nuid: Current.nuid)
      .and_return(AtlasRb::Mash.new('resource_id' => resource_id, 'events' => events))
    render partial: 'audit_events/history', locals: { resource_id: resource_id }
  end

  def event(action:, actor: '000000002', on_behalf_of: nil)
    { 'action'            => action,
      'actor_nuid'        => actor,
      'occurred_at'       => '2026-05-26T12:34:56Z',
      'on_behalf_of_nuid' => on_behalf_of }
  end

  context 'when the user cannot read audit events' do
    it 'renders nothing — no shell, no atlas_rb call' do
      allow(view).to receive(:can?).with(:read, :audit_event).and_return(false)
      expect(AtlasRb::Resource).not_to receive(:history)
      render partial: 'audit_events/history', locals: { resource_id: resource_id }
      expect(rendered).to be_blank
    end
  end

  context 'when the user can read audit events but the history is empty' do
    before { render_with(events: []) }

    it 'renders the empty-state copy without a table' do
      expect(rendered).to include('No recorded events')
      expect(rendered).to include('Actions taken against this resource will appear here.')
      expect(rendered).not_to have_css('table.audit-event-table')
    end

    it 'still renders the section shell + title' do
      expect(rendered).to have_css('.audit-history .audit-history__title', text: 'Audit log')
    end
  end

  context 'with events' do
    let(:events) do
      [event(action: 'create'),
       event(action: 'update'),
       event(action: 'tombstone'),
       event(action: 'restore'),
       event(action: 'mystery_action')]
    end

    before { render_with(events: events) }

    # Hidden until audit_filter_controller builds its options from the rows,
    # so the page reads the same without JavaScript.
    it 'renders the action filter hidden, for the Stimulus controller to reveal' do
      expect(rendered).to have_css('.audit-history[data-controller="audit-filter"]')
      expect(rendered).to have_css('.audit-history__filter[hidden] select[data-action="audit-filter#filter"]', visible: :all)
    end

    it 'renders the section header with title and event count' do
      expect(rendered).to have_css('.audit-history__title', text: 'Audit log')
      expect(rendered).to have_css('.audit-history__count', text: '5 events')
      expect(rendered).to have_css('.audit-history__subtitle', text: 'Reverse chronological')
    end

    it 'renders four column headers — Date / Action / Type / Agent (actor+on-behalf merged)' do
      %w[Date Action Type Agent].each do |label|
        expect(rendered).to have_css('table.audit-event-table thead th', text: label)
      end
      expect(rendered).not_to have_css('table.audit-event-table thead th', text: 'On behalf of')
    end

    it 'renders one row per event, in the order Atlas returns them' do
      modifiers = Capybara.string(rendered).all('table.audit-event-table tbody tr.audit-event')
                          .map { |row| row[:class][/audit-event--(\w+)/, 1] }
      expect(modifiers).to eq(%w[create update tombstone restore generic])
    end
  end

  # One batch for the table, not one lookup per row.
  it 'primes every actor and on-behalf NUID in a single resolver call' do
    allow(NuidResolver).to receive(:names_for).and_return({})
    allow(NuidResolver).to receive(:name_for).and_return(nil)

    render_with(events: [event(action: 'create', actor: '000000002'),
                         event(action: 'update', actor: '000000004', on_behalf_of: '000000005')])

    expect(NuidResolver).to have_received(:names_for)
      .with(array_including('000000002', '000000004', '000000005')).once
  end
end
