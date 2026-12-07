# frozen_string_literal: true

require 'rails_helper'

# A destructive confirmation opens with Cancel focused, so a reflexive Enter
# declines. Bootstrap focuses the modal element on open, which a component spec
# cannot see, so this checks focus in the browser.
RSpec.describe 'Delete confirmation focus', :browser, type: :system do
  before(:all) do
    Current.nuid = AtlasFixtures::ADMIN_NUID
    @collection = create_collection(create_community(public: true).id, public: true)
  end

  before { sign_in_as(admin_nuid) }

  it 'focuses Cancel when the dialog opens' do
    visit "/collections/#{@collection.id}"

    click_link 'Delete'

    expect(page).to have_css("#tombstone-modal-#{@collection.id}.show")
    expect(page).to have_css("#tombstone-modal-#{@collection.id} .modal-footer button:focus", text: 'Cancel')
  end
end
