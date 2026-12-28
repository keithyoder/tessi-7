# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ExcecoesController, type: :controller do
  render_views

  let(:contrato) { create(:contrato) }
  let!(:vigente) do
    Excecao.create!(contrato: contrato, tipo: :Desbloqueio, valido_ate: Time.zone.today, usuario: 'Ana')
  end
  let!(:expirada) do
    Excecao.create!(contrato: contrato, tipo: :Bloqueio, valido_ate: Time.zone.yesterday, usuario: 'Bia')
  end

  before { sign_in create(:user, role: :admin) }

  describe 'GET #index' do
    def listadas(params = {})
      get :index, params: params
      expect(response).to be_successful
      # O link de cada linha identifica as exceções listadas, na ordem da tabela
      response.body.scan(%r{href="/excecoes/(\d+)"}).flatten.map { |id| Excecao.find(id) }
    end

    it 'mostra apenas as vigentes por padrão' do
      expect(listadas).to eq([vigente])
    end

    it 'filtra as expiradas' do
      expect(listadas(situacao: 'expiradas')).to eq([expirada])
    end

    it 'mostra todas, das mais recentes para as mais antigas' do
      expect(listadas(situacao: 'todas')).to eq([vigente, expirada])
    end

    it 'filtra por tipo' do
      expect(listadas(situacao: 'todas', q: { tipo_eq: '1' })).to eq([expirada])
    end

    it 'busca pelo nome do cliente' do
      expect(listadas(q: { contrato_pessoa_nome_cont: contrato.pessoa.nome })).to eq([vigente])
      expect(listadas(q: { contrato_pessoa_nome_cont: 'inexistente' })).to be_empty
    end
  end

  describe 'demais páginas' do
    it 'abre a exceção' do
      get :show, params: { id: vigente.id }
      expect(response).to be_successful
    end

    it 'abre o formulário de nova exceção' do
      get :new
      expect(response).to be_successful
    end

    it 'abre o formulário de edição' do
      get :edit, params: { id: vigente.id }
      expect(response).to be_successful
    end
  end

  describe 'gravação' do
    let(:atributos) { { contrato_id: contrato.id, tipo: 'Desbloqueio', valido_ate: Time.zone.tomorrow } }

    it 'cria a exceção' do
      expect { post :create, params: { excecao: atributos } }.to change(Excecao, :count).by(1)
      expect(response).to redirect_to(Excecao.last)
    end

    it 'reexibe o formulário sem contrato' do
      post :create, params: { excecao: atributos.merge(contrato_id: '') }
      expect(response).to have_http_status(422)
    end

    it 'atualiza a exceção' do
      patch :update, params: { id: vigente.id, excecao: { valido_ate: Time.zone.tomorrow } }
      expect(vigente.reload.valido_ate).to eq(Time.zone.tomorrow)
    end

    it 'exclui a exceção' do
      expect { delete :destroy, params: { id: vigente.id } }.to change(Excecao, :count).by(-1)
      expect(response).to redirect_to(excecoes_url)
    end

    it 'mantém na lista o contrato cancelado da exceção em edição' do
      contrato.update_column(:cancelamento, Time.zone.today) # rubocop:disable Rails/SkipsModelValidations
      get :edit, params: { id: vigente.id }
      expect(response.body).to include(contrato.contrato_e_nome)
    end
  end
end
