# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::VisibilityControlComponent, type: :component do
  def render_control(resource: 'collection', public: true, public_allowed: true, narrowing_allowed: nil, parent: nil, **args)
    render_inline(described_class.new(resource: resource, public: public, public_allowed: public_allowed,
                                      narrowing_allowed: narrowing_allowed, parent: parent, **args))
  end

  it 'offers Public and Private under its heading, with the current setting selected' do
    render_control(public: false)

    expect(page).to have_css('h5', text: 'General Permissions')
    expect(page).to have_css('select#mass[name="mass"] option[value="private"][selected]', visible: :all)
    expect(page).to have_text("Selecting 'private' will restrict visibility to groups you explicitly choose.")
  end

  # A community's Private hides only its own page, so it gets its own copy.
  it 'explains that a private community does not hide its collections' do
    render_control(resource: 'community')

    expect(page).to have_text('It does not restrict the collections inside it.')
  end

  describe 'when the user may not narrow a public resource' do
    it 'locks it public and points at the request form below' do
      render_control(narrowing_allowed: false)

      expect(page).to have_no_css('select#mass')
      expect(page).to have_css('input[type="hidden"][name="mass"][value="public"]', visible: :all)
      expect(page).to have_text('Use “Ask to restrict this collection” below.')
    end

    it 'points at the Edit page on a create form' do
      render_control(resource: 'community', narrowing_allowed: false, creating: true)

      expect(page).to have_text('Once it exists, use “Ask to restrict this community” on its Edit page.')
    end
  end

  describe 'when the parent is private' do
    let(:parent) { { 'klass' => 'Community', 'title' => 'Archives East' } }

    # The hidden field keeps mass_permissions writing the read ACL definitively.
    it 'withholds the choice but still submits mass=private' do
      render_control(public: false, public_allowed: false, parent: parent)

      expect(page).to have_no_css('select#mass')
      expect(page).to have_css('input[type="hidden"][name="mass"][value="private"]', visible: :all)
      expect(page).to have_text('“Archives East” is private, so this collection can\'t be made public.')
      expect(page).to have_text('Make the community public first to change this.')
    end

    it 'warns that a public resource will become private on save' do
      render_control(public: true, public_allowed: false, parent: parent)

      expect(page).to have_css('.fa-globe')
      expect(page).to have_text('This collection is public and will become private when you save.')
    end

    it 'calls an unnamed parent kind "parent"' do
      render_control(public: false, public_allowed: false, parent: { 'title' => 'The destination container' })

      expect(page).to have_text('Make the parent public first to change this.')
    end
  end
end
