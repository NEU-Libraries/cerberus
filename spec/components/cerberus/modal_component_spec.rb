# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::ModalComponent, type: :component do
  it 'draws a faded, centred dialog labelled by its title, over the block' do
    render_inline(described_class.new(id: 'downloadsModal', title: 'Downloads')) do
      '<div class="modal-body">rows</div>'.html_safe
    end

    modal = page.find('.modal.fade#downloadsModal[tabindex="-1"][aria-hidden="true"]', visible: :all)
    expect(modal['aria-labelledby']).to eq('downloadsModal-label')
    expect(page).to have_css('.modal-dialog.modal-dialog-centered > .modal-content > .modal-header', visible: :all)
    expect(page).to have_css('h2.modal-title.h5#downloadsModal-label', text: 'Downloads', visible: :all)
    expect(page).to have_css('button.btn-close[data-bs-dismiss="modal"][aria-label="Close"]', visible: :all)
    expect(page).to have_css('.modal-content > .modal-body', text: 'rows', visible: :all)
  end

  it 'sizes and scrolls the dialog, and adds content classes' do
    render_inline(described_class.new(id: 'm', title: 'T', size: 'lg', scrollable: true, content_class: 'text-start'))

    expect(page).to have_css('.modal-dialog.modal-lg.modal-dialog-scrollable > .modal-content.text-start', visible: :all)
  end

  it 'refuses a size Bootstrap does not have' do
    expect { described_class.new(id: 'm', title: 'T', size: 'huge') }.to raise_error(ArgumentError)
  end

  describe 'wiring lazy_modal_controller.js' do
    it 'names the trigger key that holds the URL, for a modal that loads on every open' do
      render_inline(described_class.new(id: 'm', title: 'T', lazy_url_key: 'downloadsUrl'))

      expect(page).to have_css('.modal[data-controller="lazy-modal"][data-lazy-modal-url-key-value="downloadsUrl"]',
                               visible: :all)
    end

    it 'sets only the controller, for a modal whose frame loads once' do
      render_inline(described_class.new(id: 'm', title: 'T', lazy_url_key: true))

      modal = page.find('.modal', visible: :all)
      expect(modal['data-controller']).to eq('lazy-modal')
      expect(modal['data-lazy-modal-url-key-value']).to be_nil
    end

    it 'leaves the controller off a modal that loads nothing' do
      render_inline(described_class.new(id: 'm', title: 'T'))

      expect(page.find('.modal', visible: :all)['data-controller']).to be_nil
    end
  end
end
