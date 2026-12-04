# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'The theme switch', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:user) do
    User.new(email: 'reader@example.com', password: 'password',
             nuid: '000000005', role: 'standard', groups: [])
  end

  def html_tag
    response.body[/<html[^>]*>/]
  end

  it 'refuses a guest' do
    patch '/appearance', params: { theme: 'dark' }

    expect(response).to have_http_status(:forbidden)
    expect(response.cookies['drs_theme']).to be_nil
  end

  context 'when signed in' do
    before { sign_in user }

    it 'stores the dark theme and returns to the Appearance card' do
      patch '/appearance', params: { theme: 'dark' }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(my_drs_path(anchor: 'appearance'))
      expect(cookies['drs_theme']).to eq('dark')
    end

    it 'clears the cookie when the switch is turned off' do
      patch '/appearance', params: { theme: 'dark' }
      patch '/appearance'

      expect(cookies['drs_theme']).to be_blank
    end

    it 'renders the dark theme on <html> once chosen' do
      patch '/appearance', params: { theme: 'dark' }
      get '/'

      expect(html_tag).to include('data-bs-theme="dark"')
    end

    it 'renders the light theme by default' do
      get '/'

      expect(html_tag).not_to include('data-bs-theme')
    end
  end

  it 'gives a guest the light theme even with the cookie set' do
    cookies['drs_theme'] = 'dark'
    get '/'

    expect(html_tag).not_to include('data-bs-theme')
  end
end
