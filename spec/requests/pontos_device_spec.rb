# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Página do ponto com device', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:ponto) { create(:ponto, :radio, ip: '192.0.2.80') }

  before { sign_in create(:user, :admin) }

  %i[generico_device mikrotik_device].each do |tipo|
    it "abre um ponto de rádio com #{tipo}, que não informa sinal nem conectados" do
      create(tipo, deviceable: ponto, mac: '02:00:00:00:00:01')

      get ponto_path(ponto)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('02:00:00:00:00:01')
      expect(response.body).not_to include('Sinal / Ruído')
    end
  end

  it 'continua mostrando as leituras de um Ubiquiti' do
    create(:ubiquiti_device, deviceable: ponto, senha: 'segredo', signal: -60, noise: -95, conectados: 12)

    get ponto_path(ponto)

    expect(response.body).to include('-60 / -95 dBm')
    expect(response.parsed_body.text).to match(/Conectados\s*12/)
  end
end
