# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::TombstoneModalComponent, type: :component do
  let(:targets) do
    instance_double(TombstoneTargets, counts:      { 'Work' => 412, 'Collection' => 3, 'Community' => 0 },
                                      over_limit?: false)
  end

  def render_modal(**args)
    render_inline(described_class.new(id: 'c1', kind: 'collection', path: '/collections/c1/tombstone',
                                      choose_reason: true, **args))
  end

  it 'scopes the trigger, dialog and label to the resource id' do
    render_modal

    expect(page).to have_css('a.px-3[href="#tombstone-modal-c1"][data-bs-toggle="modal"]', text: 'Delete')
    expect(page).to have_css('.modal.fade#tombstone-modal-c1[aria-labelledby="tombstone-modal-c1-label"]', visible: :all)
  end

  it 'marks Cancel as the button the dialog focuses on open' do
    render_modal

    expect(page).to have_css('.modal[data-controller="modal-focus"]', visible: :all)
    expect(page).to have_css('.modal-footer button[data-modal-focus-target="initial"]', text: 'Cancel', visible: :all)
  end

  it 'asks the plain question when nothing is cascaded' do
    render_modal

    expect(rendered_content).to include('Are you sure you want to delete this', '>Delete<')
    expect(rendered_content).not_to include('confirm_title', 'modal-lg')
  end

  it 'offers the removal reasons to a user who chooses one' do
    render_modal

    expect(page).to have_css('select#tombstone-reason-c1[name="reason"][required]', visible: :all)
  end

  it "records the curator's discretion for a user who does not choose" do
    render_modal(choose_reason: false)

    expect(page).to have_no_css('select[name="reason"]', visible: :all)
    expect(page.find("input[type='hidden'][name='reason']", visible: :all).value).to eq(TombstoneReasons::CURATOR)
  end

  context 'with a cascade' do
    it 'counts what it removes, warns there is no one-step restore, and asks for the title' do
      render_modal(cascade: targets, title: 'Working <sup>2</sup>  Papers')

      expect(rendered_content).to include('<li>412 works</li>', '<li>3 collections</li>', 'modal-lg',
                                          'This removes', 'There is no one-step restore for this collection',
                                          'name="confirm_title"', 'name="cascade"',
                                          'Delete this collection and everything in it')
      # The title to type is plain text: nobody types the markup.
      expect(rendered_content).to include('data-confirm-title-expected-value="Working 2 Papers"')
      expect(rendered_content).not_to include('0 communities')
    end

    it 'offers nothing to confirm over the limit' do
      allow(targets).to receive(:over_limit?).and_return(true)

      render_modal(cascade: targets, title: 'Working Papers')

      expect(rendered_content).to include('Ask the development team to delete this collection')
      expect(rendered_content).not_to include('name="confirm_title"', 'type="submit"')
    end
  end
end
