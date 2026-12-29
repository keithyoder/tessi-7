# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ServidoresController, type: :controller do
  before { sign_in create(:user, :admin) }

  describe 'PATCH #update' do
    let(:servidor) { create(:servidor, radius_secret: 'secret_antigo') }

    context 'com radius_secret em branco' do
      it 'mantém o secret atual' do
        patch :update, params: { id: servidor.id, servidor: { nome: 'Novo nome', radius_secret: '' } }

        expect(servidor.reload.radius_secret).to eq('secret_antigo')
      end

      it 'atualiza os demais atributos' do
        patch :update, params: { id: servidor.id, servidor: { nome: 'Novo nome', radius_porta: 1813, radius_secret: '' } }

        expect(servidor.reload).to have_attributes(nome: 'Novo nome', radius_porta: 1813)
      end
    end

    context 'sem o parâmetro radius_secret' do
      it 'mantém o secret atual' do
        patch :update, params: { id: servidor.id, servidor: { nome: 'Novo nome' } }

        expect(servidor.reload.radius_secret).to eq('secret_antigo')
      end
    end

    context 'com radius_secret informado' do
      it 'altera o secret' do
        patch :update, params: { id: servidor.id, servidor: { radius_secret: 'secret_novo' } }

        expect(servidor.reload.radius_secret).to eq('secret_novo')
      end
    end
  end

  describe 'POST #create' do
    it 'grava o radius_secret informado' do
      expect do
        post :create, params: { servidor: { nome: 'Servidor novo', ip: '10.9.9.9', radius_secret: 'secret_criado' } }
      end.to change(Servidor, :count).by(1)

      expect(Servidor.last.radius_secret).to eq('secret_criado')
    end
  end

  describe 'GET #edit' do
    render_views

    it 'não exibe o secret no formulário e avisa que ele será mantido' do
      servidor = create(:servidor, radius_secret: 'secret_antigo')

      get :edit, params: { id: servidor.id }

      expect(response.body).not_to include('secret_antigo')
      expect(response.body).to include('deixe em branco para manter o atual')
    end
  end

  describe 'GET #mapa' do
    it 'envia ao navegador os dados do mapa sem as senhas' do
      ponto = create(:ponto, nome: 'Ponto do mapa', senha: 'senha-do-ponto')
      create(:conexao, ponto: ponto, senha: 'senha-da-conexao', latitude: -8.1, longitude: -36.1)

      get :mapa, params: { id: ponto.servidor_id }

      json = controller.view_assigns['desconectadas']
      expect(JSON.parse(json).first).to include('ip', 'pessoa', 'ponto' => hash_including('nome' => 'Ponto do mapa'))
      expect(json).not_to include('senha')
    end
  end
end
