# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Backups de devices', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:elemento) { create(:radio, nome: 'Rádio Alfa', ip: '192.0.2.70') }
  let(:dono) { elemento }
  let(:device) { create(:ubiquiti_device, deviceable: dono) }
  let!(:backup) { DeviceBackup.store(device, "linha=1\n") }

  before { sign_in create(:user, :admin) }

  def link_voltar
    response.parsed_body.css('a').find { |link| link.text.include?('Voltar') }['href']
  end

  context 'com um ElementoRede como dono' do
    it 'lista os backups' do
      get device_backups_path(device)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Backups — Rádio Alfa', '192.0.2.70', backup.checksum.first(12))
    end

    it 'mostra o backup e volta para a lista, porque o elemento ainda não tem página' do
      get device_backup_path(device, backup)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Backup - Rádio Alfa')
      expect(link_voltar).to eq(device_backups_path(device))
    end

    it 'baixa o arquivo com o nome do elemento' do
      get download_device_backup_path(device, backup)

      expect(response.body).to eq("linha=1\n")
      expect(response.headers['Content-Disposition']).to match(/filename\*=UTF-8''R%C3%A1dio%20Alfa-\d{12}\.cfg/)
    end
  end

  context 'com um Ponto como dono' do
    let(:dono) { create(:ponto, nome: 'Setor Beta', ip: '192.0.2.71') }

    it 'lista os backups' do
      get device_backups_path(device)

      expect(response.body).to include('Backups — Setor Beta')
    end

    it 'volta para o ponto' do
      get device_backup_path(device, backup)

      expect(link_voltar).to eq(ponto_path(dono))
    end
  end

  context 'com um Servidor como dono' do
    let(:dono) { create(:servidor, ip: '192.0.2.72') }

    it 'volta para o servidor' do
      get device_backup_path(device, backup)

      expect(link_voltar).to eq(servidor_path(dono))
    end
  end

  context 'com uma Conexao como dona' do
    let(:dono) { create(:conexao, ip: '192.0.2.73') }

    it 'volta para a conexão' do
      get device_backup_path(device, backup)

      expect(link_voltar).to eq(conexao_path(dono))
    end
  end

  context 'com uma ponta de enlace como dona' do
    let(:dono) { create(:enlace).ponta_a }

    it 'volta para o enlace' do
      get device_backup_path(device, backup)

      expect(link_voltar).to eq(enlace_path(dono.enlace))
    end
  end

  context 'sem dono' do
    let(:dono) { nil }

    it 'lista e mostra os backups' do
      get device_backups_path(device)
      expect(response).to have_http_status(:ok)

      get device_backup_path(device, backup)
      expect(link_voltar).to eq(device_backups_path(device))
    end
  end
end
