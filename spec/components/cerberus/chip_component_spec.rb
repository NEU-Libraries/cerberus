# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::ChipComponent, type: :component do
  it 'draws the chip class, a decorative solid icon and the label' do
    render_inline(described_class.new(css_class: 'ledger-chip', icon: 'fa-book')) { 'Load' }

    expect(page).to have_css('span.ledger-chip > i.fa-solid.fa-book[aria-hidden="true"]')
    expect(page).to have_css('span.ledger-chip', text: 'Load')
  end

  it 'adds spacing to the icon for a chip without a CSS gap' do
    render_inline(described_class.new(css_class: 'usage-scope__chip', icon: 'fa-filter', icon_class: 'me-1')) { 'Filtered' }

    expect(page).to have_css('i.fa-solid.fa-filter.me-1')
  end

  it 'draws the clear link after the label' do
    render_inline(described_class.new(css_class: 'usage-scope__chip', icon: 'fa-thumbtack')) do |chip|
      chip.with_clear { '<a class="usage-scope__chip-clear" href="/x" aria-label="Clear item scope">x</a>'.html_safe }
      'Scoped to: A work'
    end

    expect(page).to have_css('span.usage-scope__chip > a.usage-scope__chip-clear[aria-label="Clear item scope"]')
    expect(page.find('span.usage-scope__chip').text.squish).to eq('Scoped to: A work x')
  end
end
