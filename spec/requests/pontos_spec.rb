# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Pontos', type: :request do
  include Devise::Test::IntegrationHelpers

  before { sign_in create(:user, :admin) }

  describe 'GET /pontos' do
    it 'abre o novo ponto fora do frame da listagem' do
      get '/pontos'

      link = response.parsed_body.at_css("turbo-frame#pontos_index a[href='/pontos/new']")
      expect(link['data-turbo-frame']).to eq('_top')
    end
  end
end
