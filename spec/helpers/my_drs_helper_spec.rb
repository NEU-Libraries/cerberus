# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MyDrsHelper do
  # The bare test controller lacks ImpersonationSession's helper_method, so a
  # verifying partial double rejects a stub of effective_user.
  def as(user)
    helper.define_singleton_method(:effective_user) { user }
  end

  def name_html
    Capybara.string(helper.my_drs_name('Ann Archivist', link_class: 'nav-link', text_class: 'plain'))
  end

  it 'links the name to My DRS for someone with a NUID' do
    as User.new(nuid: '000000002', role: 'staff')

    expect(name_html).to have_link('Ann Archivist', href: my_drs_path, class: 'nav-link')
  end

  it 'leaves the name plain for someone with no NUID, whom My DRS turns away' do
    as User.new(nuid: nil, role: 'staff')

    expect(name_html).to have_no_link
    expect(name_html).to have_css('span.plain', text: 'Ann Archivist')
  end

  it 'leaves the name plain for a guest' do
    as User.new(nuid: '000000009', role: 'guest')

    expect(name_html).to have_no_link
  end
end
