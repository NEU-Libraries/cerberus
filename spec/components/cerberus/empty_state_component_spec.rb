# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::EmptyStateComponent, type: :component do
  it 'renders the icon, title and hint, with the hint tight under the title' do
    render_inline(described_class.new(icon: 'fa-user', title: 'No people registered')) { 'Create a Person.' }

    expect(page).to have_css('.admin-registry__empty i.fa-solid.fa-user.admin-registry__empty-icon[aria-hidden="true"]')
    expect(page).to have_css('p.fw-semibold.text-body.mb-1', text: 'No people registered')
    expect(page).to have_css('p.small.text-muted.mb-0', text: 'Create a Person.')
  end

  it 'puts the gap above the action on the last line' do
    render_inline(described_class.new(title: 'No messages')) do |empty|
      empty.with_action { '<a class="btn" href="/new">Write</a>'.html_safe }
      'From other users.'
    end

    expect(page).to have_css('p.text-muted.mb-3', text: 'From other users.')
    expect(page).to have_css('.admin-registry__empty > a.btn', text: 'Write')
  end

  it 'gives a title with no hint the gap above the action' do
    render_inline(described_class.new(title: 'No match')) do |empty|
      empty.with_action { 'Clear' }
      nil
    end

    expect(page).to have_css('p.fw-semibold.mb-3', text: 'No match')
    expect(page).to have_no_css('p.text-muted')
  end

  it 'renders a hint alone, with no icon or title' do
    render_inline(described_class.new) { 'No more people.' }

    expect(page).to have_no_css('i')
    expect(page).to have_no_css('p.fw-semibold')
    expect(page).to have_css('p.small.text-muted.mb-0', text: 'No more people.')
  end

  it 'adds an extra icon class, as the processing state does' do
    render_inline(described_class.new(icon: 'fa-arrows-rotate fa-spin', icon_class: 'admin-registry__empty-icon--processing'))

    expect(page).to have_css('i.fa-arrows-rotate.fa-spin.admin-registry__empty-icon.admin-registry__empty-icon--processing')
  end
end
