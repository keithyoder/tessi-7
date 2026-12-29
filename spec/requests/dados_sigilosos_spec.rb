# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Dados sigilosos da infraestrutura', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:servidor) do
    create(:servidor, nome: 'Concentrador Exemplo', ip: '192.0.2.1', ativo: true, usuario: 'usuario-exemplo',
                      senha: 'senha-exemplo', snmp_comunidade: 'comunidade-exemplo', radius_secret: 'secret-exemplo')
  end
  let(:ponto) { create(:ponto, servidor: servidor, ip: '192.0.2.2', senha: 'senha-do-ponto') }
  let(:segredos) { %w[senha-exemplo comunidade-exemplo secret-exemplo] }

  before do
    ping = instance_double(Net::Ping::External, ping?: true)
    allow(Net::Ping::External).to receive(:new).and_return(ping)
  end

  %i[tecnico_n1 financeiro_n1 financeiro_n2].each do |cargo|
    context "com o cargo #{cargo}, que não edita a infraestrutura" do
      before { sign_in create(:user, cargo) }

      it 'mascara os dados na página do concentrador' do
        get servidor_path(servidor)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(SigiloHelper::MASCARA)
        expect(response.body).not_to include(*segredos)
      end

      it 'mascara a senha do ponto sem dispositivo' do
        get ponto_path(ponto)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(SigiloHelper::MASCARA)
        expect(response.body).not_to include('senha-do-ponto')
      end

      it 'mascara a senha do dispositivo do ponto' do
        create(:ubiquiti_device, deviceable: ponto, senha: 'senha-do-device')

        get ponto_path(ponto)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(SigiloHelper::MASCARA)
        expect(response.body).not_to include('senha-do-device')
      end

      it 'não abre os formulários de edição' do
        [edit_servidor_path(servidor), edit_ponto_path(ponto)].each do |caminho|
          get caminho

          expect(response).to redirect_to(root_url)
        end
      end
    end
  end

  %i[admin tecnico_n2].each do |cargo|
    context "com o cargo #{cargo}, que edita a infraestrutura" do
      before { sign_in create(:user, cargo) }

      it 'mostra os dados do concentrador' do
        get servidor_path(servidor)

        expect(response.body).to include(*segredos)
      end

      it 'mostra a senha do ponto e a do dispositivo' do
        get ponto_path(ponto)
        expect(response.body).to include('senha-do-ponto')

        create(:ubiquiti_device, deviceable: ponto, senha: 'senha-do-device')
        get ponto_path(ponto)
        expect(response.body).to include('senha-do-device')
      end
    end
  end

  describe 'exportações do concentrador' do
    before { sign_in create(:user, :admin) }

    it 'não inclui credenciais no JSON' do
      get servidor_path(servidor, format: :json)

      expect(response.parsed_body).to include('nome' => 'Concentrador Exemplo')
      expect(response.parsed_body.keys).not_to include('usuario', 'senha', 'snmp_comunidade', 'radius_secret')
    end

    it 'não inclui credenciais no CSV' do
      servidor
      get servidores_path(format: :csv)

      expect(response.body).to include('Concentrador Exemplo')
      expect(response.body).not_to include('snmp_comunidade')
      expect(response.body).not_to include('usuario-exemplo', *segredos)
    end
  end
end
