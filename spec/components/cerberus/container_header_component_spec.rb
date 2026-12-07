# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::ContainerHeaderComponent, type: :component do
  let(:resource) do
    Struct.new(:id, :title, :description, :thumbnail, :thumbnail_2x, keyword_init: true)
          .new(id: 'col123', title: 'Field Notes', description: 'Notes from the field.', thumbnail: nil, thumbnail_2x: nil)
  end

  def render_header(signed_in: true, edit_path: '/collections/col123/edit', searchable: true, &)
    allow(vc_test_controller).to receive(:user_signed_in?).and_return(signed_in)
    render_inline(described_class.new(resource: resource, kind: 'Collection', path: '/collections/col123',
                                      edit_path: edit_path, searchable: searchable), &)
  end

  it 'draws the title, the type with its catalog icon, and the description on the heading plate' do
    render_header

    expect(page).to have_css('.container.well.rounded-3 h3', text: 'Field Notes')
    expect(page).to have_css('h5.text-subtle', text: 'Collection')
    expect(page).to have_css('h5 span.fa-solid.fa-folder-open[aria-hidden="true"]')
    expect(page).to have_css('.container-description', text: 'Notes from the field.')
  end

  it 'offers the scoped search, named for the kind, only when searchable' do
    render_header
    expect(page).to have_css('.scoped-search-wrap form[action="/collections/col123"]')
    expect(page).to have_css('input[placeholder="Search this collection"]')

    render_header(searchable: false)
    expect(page).to have_no_css('.scoped-search-wrap')
  end

  # The edit page picks its tab from the URL fragment after load, which a
  # Turbo visit would race.
  it 'links Edit with a full page load' do
    render_header

    expect(page).to have_css('a[href="/collections/col123/edit"][data-turbo="false"]', text: 'Edit')
  end

  it 'draws the delete slot beside Edit' do
    render_header { |header| header.with_delete { 'Delete control' } }

    expect(page).to have_css('.float-end', text: /Edit\s+Delete control/)
  end

  it 'shows no controls to a guest, or to a user with nothing to offer' do
    render_header(signed_in: false) { |header| header.with_delete { 'Delete control' } }
    expect(page).to have_no_css('.float-end')

    render_header(edit_path: nil)
    expect(page).to have_no_css('.float-end')
  end

  it 'draws no thumbnail column when the resource has none' do
    render_header

    expect(page).to have_no_css('.document-thumbnail')
  end
end
