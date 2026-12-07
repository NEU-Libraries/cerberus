# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Cerberus::DerivativeTierComponent, type: :component do
  let(:groups) { [%w[g:arch Archivists], %w[g:staff Staff]] }

  def tier(name, policy = nil)
    described_class.new(tier: name, sentinel: (Sentinel.new(policy: policy) if policy), groups: groups,
                        open_label: 'Inherit from collection')
  end

  describe 'the tier label and note' do
    it 'names a known tier and its resolution note' do
      expect(tier('service')).to have_attributes(label: 'Service', note: 'Full-resolution deep-zoom')
    end

    it 'covers the original and independent-media tiers' do
      expect(tier('original')).to have_attributes(label: 'Original', note: 'Full-resolution source file')
      expect(tier('pdf')).to have_attributes(label: 'PDF', note: 'Downloadable PDF file')
    end

    it 'has a label and note for every tier a Sentinel can author' do
      expect(described_class::META.keys).to include(*Sentinel::TIERS)
    end
  end

  describe 'the form state' do
    it 'reads Public for an absent Sentinel' do
      expect(tier('large')).to have_attributes(restricted?: false, restricted_groups: [])
    end

    it 'reads Public for a tier explicitly set to public' do
      expect(tier('small', 'small' => ['public'])).to have_attributes(restricted?: false, restricted_groups: [])
    end

    it 'reads Restricted with the tier groups checked' do
      expect(tier('large', 'large' => %w[g:arch g:staff]))
        .to have_attributes(restricted?: true, restricted_groups: %w[g:arch g:staff])
    end

    it 'reads Restricted (to nobody) for an explicit empty group list' do
      expect(tier('service', 'service' => [])).to have_attributes(restricted?: true, restricted_groups: [])
    end
  end

  it 'checks Public and hides the picker for an open tier' do
    render_inline(tier('large'))

    expect(page).to have_css('input#large-public[name="sentinel[large][mode]"][checked]')
    expect(page).to have_css('label[for="large-public"]', text: 'Inherit from collection')
    expect(page).to have_css('.derivative-tier__groups.d-none', visible: :all)
  end

  it 'checks Restrict and lists each group with its hidden field' do
    render_inline(tier('large', 'large' => %w[g:arch]))

    expect(page).to have_css('input#large-restrict[checked]')
    expect(page).to have_css('.derivative-tier__row .js-label', text: 'Archivists')
    expect(page).to have_css('input[type="hidden"][name="sentinel[large][groups][]"][value="g:arch"]', visible: :all)
  end

  # Saving would drop a group the registry no longer names if it did not render.
  it 'keeps a stored group the registry no longer names, under its raw id' do
    render_inline(tier('large', 'large' => %w[g:gone]))

    expect(page).to have_css('.derivative-tier__row .js-label', text: 'g:gone')
    expect(page).to have_css('input[type="hidden"][value="g:gone"]', visible: :all)
  end

  it 'names the tier in the add and remove buttons' do
    render_inline(tier('large', 'large' => %w[g:arch]))

    expect(page).to have_css('button[aria-label="Add group to Large"]')
    expect(page).to have_css('button[aria-label="Remove group from Large"]')
  end

  it 'says so when the user has no groups to restrict to' do
    render_inline(described_class.new(tier: 'large', sentinel: nil, groups: [], open_label: 'Inherit from the work'))

    expect(page).to have_text("You aren't a member of any groups to restrict this tier to.")
    expect(page).to have_no_css('.derivative-tier__entry', visible: :all)
  end
end
