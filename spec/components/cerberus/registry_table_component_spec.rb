# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::RegistryTableComponent, type: :component do
  it 'draws the scrolling wrapper, the table classes and a scoped header cell per column' do
    render_inline(described_class.new(columns: ['Title', { label: 'Views', class: 'text-end' }])) do
      '<tr><td>A work</td><td>3</td></tr>'.html_safe
    end

    expect(page).to have_css('div.table-responsive > table.table.table-borderless.admin-registry-table')
    expect(page).to have_css('thead th[scope="col"]', text: 'Title')
    expect(page).to have_css('thead th.text-end[scope="col"]', text: 'Views')
    expect(page).to have_css('tbody > tr > td', text: 'A work')
  end

  it 'names a hidden column for screen readers only' do
    render_inline(described_class.new(columns: [{ label: 'Actions', hidden: true }]))

    expect(page).to have_css('th[scope="col"] > span.visually-hidden', text: 'Actions')
  end

  it 'draws hand-written header cells and a caption from their slots' do
    render_inline(described_class.new(columns: ['Ignored'])) do |table|
      table.with_caption { '<caption>Matches</caption>'.html_safe }
      table.with_head { '<th scope="col">From</th>'.html_safe }
      nil
    end

    expect(page).to have_css('table > caption', text: 'Matches')
    expect(page).to have_css('thead th', text: 'From')
    expect(page).to have_no_css('th', text: 'Ignored')
  end

  it 'draws no header row for a table without columns' do
    render_inline(described_class.new) { '<tr><td>Waiting</td></tr>'.html_safe }

    expect(page).to have_no_css('thead')
  end

  it 'adds extra classes and table attributes' do
    render_inline(described_class.new(table_class: 'ledger-table', wrapper_class: 'mt-3', html: { 'aria-label' => 'Jobs' }))

    expect(page).to have_css('div.table-responsive.mt-3 > table.admin-registry-table.ledger-table[aria-label="Jobs"]')
  end
end
