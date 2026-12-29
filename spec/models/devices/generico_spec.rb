# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Devices::Generico do
  let(:equipamento) { create(:equipamento, fabricante: 'Fabricante Exemplo', modelo: 'SW-24', tipo: :Switch) }

  it 'registra o modelo do equipamento de um ElementoRede' do
    olt = create(:olt)
    create(:generico_device, deviceable: olt, equipamento: equipamento)

    expect(olt.reload.device).to be_a(described_class)
    expect(olt.device.equipamento).to eq(equipamento)
  end

  it 'grava o MAC em branco como NULL e aceita vários sem MAC' do
    devices = ['', ' ', nil].map { |mac| create(:generico_device, mac: mac) }

    expect(described_class.where(id: devices, mac: nil).count).to eq(3)
  end

  it 'continua recusando um MAC repetido' do
    create(:generico_device, mac: '02:00:00:00:00:01')

    expect(build(:generico_device, mac: '02:00:00:00:00:01')).not_to be_valid
  end

  it 'não lê nem configura nada' do
    device = create(:generico_device, deviceable: create(:switch))

    expect(device).to have_attributes(signal: nil, ssid: nil, frequencia: nil, distancia: nil, tx_rate: nil)
    %i[atualizar! atualizar_snmp! mk_command].each { |metodo| expect(device).not_to respond_to(metodo) }
  end

  it 'não tem credenciais padrão' do
    expect(build(:generico_device)).to have_attributes(effective_user: nil, effective_password: nil)
  end

  it 'não tem serviço de backup' do
    expect { Devices::BackupService.for(build(:generico_device)) }.to raise_error(NotImplementedError)
  end
end
