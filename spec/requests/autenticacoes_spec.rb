# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Autenticações', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:servidor) { create(:servidor, ip: '192.0.2.1') }
  let(:ponto) { create(:ponto, :fibra, servidor: servidor, ip: '192.0.2.2') }
  let(:conexao) { create(:conexao, ponto: ponto, usuario: 'cliente_teste', ip: '192.0.2.50') }

  before do
    sign_in create(:user, :admin)
    Autenticacao.create!(username: conexao.usuario, reply: 'Access-Accept', authdate: Time.current)
  end

  describe 'GET /autenticacoes' do
    def link_da_conexao(frame)
      response.parsed_body.at_css("turbo-frame##{frame} a[href='/conexoes/#{conexao.id}']")
    end

    it 'abre a conexão fora do frame da listagem' do
      get '/autenticacoes'

      expect(link_da_conexao('autenticacoes_index')['data-turbo-frame']).to eq('_top')
    end

    it 'abre a conexão fora do frame da aba de um Servidor' do
      frame = "servidor_#{servidor.id}_autenticacoes"

      get '/autenticacoes', params: { servidor_id: servidor.id }, headers: { 'Turbo-Frame' => frame }

      expect(link_da_conexao(frame)['data-turbo-frame']).to eq('_top')
    end
  end
end
