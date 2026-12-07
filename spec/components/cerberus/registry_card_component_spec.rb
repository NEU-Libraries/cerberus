# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::RegistryCardComponent, type: :component do
  it 'draws the head strip with a solid icon, the title and the count, over the body' do
    render_inline(described_class.new(icon: 'fa-tags', title: 'Group names', count: '3 entries')) { 'the body' }

    expect(page).to have_css('div.admin-registry.my-3 > header.admin-registry__head > span.admin-registry__title',
                             text: 'Group names')
    expect(page).to have_css('.admin-registry__title > i.fa-solid.fa-tags[aria-hidden="true"]')
    expect(page).to have_css('.admin-registry__title > span.admin-registry__count', text: '3 entries')
    expect(page).to have_css('div.admin-registry', text: 'the body')
  end

  it 'draws no count, subtitle or actions when none is given' do
    render_inline(described_class.new(icon: 'fa-tags', title: 'Group names'))

    expect(page).to have_no_css('.admin-registry__count')
    expect(page).to have_no_css('.admin-registry__subtitle')
    expect(page).to have_no_css('.admin-registry__head-actions')
  end

  it 'draws the meta, subtitle and actions slots in their places in the head' do
    render_inline(described_class.new(icon: 'fa-eye', title: 'Preview')) do |card|
      card.with_meta { 'source.zip' }
      card.with_subtitle { 'Marcom loader' }
      card.with_actions { 'Download all' }
      nil
    end

    expect(page).to have_css('.admin-registry__title', text: /Preview\s+source\.zip/)
    expect(page).to have_css('header > span.admin-registry__subtitle', text: 'Marcom loader')
    expect(page).to have_css('header > .admin-registry__head-actions', text: 'Download all')
  end

  it 'draws no head strip without a title' do
    render_inline(described_class.new) { 'only the body' }

    expect(page).to have_no_css('header')
    expect(page).to have_css('div.admin-registry', text: 'only the body')
  end

  it 'keeps an icon that names its own style' do
    render_inline(described_class.new(icon: 'fa-regular fa-square-caret-up', title: 'My Loaders'))

    expect(page).to have_css('i.fa-regular.fa-square-caret-up')
    expect(page).to have_no_css('i.fa-solid')
  end

  it 'uses a heading element for the title when the card is the page' do
    render_inline(described_class.new(icon: 'fa-envelope-open', title: 'Subject', title_tag: :h1, title_class: 'h6 mb-0'))

    expect(page).to have_css('h1.admin-registry__title.h6.mb-0', text: 'Subject')
  end

  it 'merges an extra class and data attributes onto the card' do
    render_inline(described_class.new(title: 'Message', html: { class: 'inbox-message', data: { controller: 'load-poll' } }))

    expect(page).to have_css('div.admin-registry.my-3.inbox-message[data-controller="load-poll"]')
  end
end
