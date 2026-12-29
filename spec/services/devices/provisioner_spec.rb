# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Devices::Provisioner do
  include AgenteSnmpHelpers

  let(:ponto) { create(:ponto, :radio, ip: '192.0.2.10') }
  let(:mac) { "\x02\x00\x00\x00\x00\x01".b }

  %i[atualizar! provisionar!].each do |metodo|
    describe "##{metodo}" do
      it 'não cria device para equipamento desconhecido' do
        simular_agente_snmp('1.3.6.1.2.1.1.1.0' => 'Equipamento Exemplo', '1.3.6.1.2.1.2.2.1.6.1' => mac)

        expect { expect(described_class.new(ponto).public_send(metodo)).to be_nil }.not_to change(Device, :count)
      end

      it 'mantém o device existente quando o equipamento não é reconhecido' do
        device = create(:ubiquiti_device, deviceable: ponto, mac: '02:00:00:00:00:09')
        simular_agente_snmp('1.3.6.1.2.1.1.1.0' => 'Equipamento Exemplo', '1.3.6.1.2.1.2.2.1.6.1' => mac)

        described_class.new(ponto.reload).public_send(metodo)

        expect(device.reload).to have_attributes(deviceable: ponto, mac: '02:00:00:00:00:09')
      end

      it 'cria o device do rádio Ubiquiti reconhecido' do
        simular_agente_snmp('1.3.6.1.2.1.1.1.0' => 'Linux 2.6.32.68 mips', '1.3.6.1.2.1.2.2.1.6.1' => mac,
                            '1.3.6.1.4.1.41112.1.4.1.1.4.1' => '5745')

        device = described_class.new(ponto).public_send(metodo)

        expect(device).to be_a(Devices::Ubiquiti).and be_persisted
        expect(device).to have_attributes(deviceable: ponto, mac: '02:00:00:00:00:01')
      end
    end
  end
end
