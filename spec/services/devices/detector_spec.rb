# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Devices::Detector do
  include AgenteSnmpHelpers

  subject(:classe) { described_class.resolve('192.0.2.10') }

  let(:sys_descr) { '1.3.6.1.2.1.1.1.0' }
  let(:sys_object_id) { '1.3.6.1.2.1.1.2.0' }
  let(:kernel_airos) { 'Linux 2.6.32.68 #1 Mon Jan 1 00:00:00 UTC 2024 mips' }
  let(:dot11_fabricante) { '1.2.840.10036.3.1.2.1.2' }
  let(:dot11_modelo) { '1.2.840.10036.3.1.2.1.3' }

  describe 'equipamentos reconhecidos' do
    it 'reconhece o airFiber pela OID de modelo' do
      simular_agente_snmp(sys_descr => 'Linux 3.14.65 armv7l',
                          '1.3.6.1.4.1.41112.1.10.1.3.2.0' => 'airFiber 5XHD')

      expect(classe).to eq(Devices::AirFiber)
    end

    it 'reconhece o airFiber legado pela OID de firmware' do
      simular_agente_snmp(sys_descr => 'Linux 2.6.33 armv5tejl',
                          '1.3.6.1.4.1.41112.1.3.2.1.40.1' => 'v4.1.0')

      expect(classe).to eq(Devices::AirFiberLegado)
    end

    it 'reconhece o Mikrotik pelo sysDescr' do
      simular_agente_snmp(sys_descr => 'RouterOS RB750Gr3')

      expect(classe).to eq(Devices::Mikrotik)
    end

    it 'reconhece o rádio airMAX pelo ramo airMAX da MIB Ubiquiti' do
      simular_agente_snmp(sys_descr => kernel_airos, '1.3.6.1.4.1.41112.1.4.1.1.4.1' => '5745')

      expect(classe).to eq(Devices::Ubiquiti)
    end

    it 'reconhece o airFiber 60 pelo ramo próprio da MIB Ubiquiti' do
      simular_agente_snmp(sys_descr => 'Linux 4.4.241 armv7l', '1.3.6.1.4.1.41112.1.11.1.1.2.1' => '69120')

      expect(classe).to eq(Devices::Ubiquiti)
    end

    %w[1.3.6.1.4.1.41112.1.4 1.3.6.1.4.1.41112.1.4.1].each do |oid|
      it "reconhece o rádio airMAX só pelo sysObjectID #{oid}" do
        simular_agente_snmp(sys_descr => kernel_airos, sys_object_id => SNMP::ObjectId.new(oid))

        expect(classe).to eq(Devices::Ubiquiti)
      end
    end

    it 'reconhece o rádio sem ramo airMAX pelo fabricante da interface sem fio, em qualquer índice' do
      simular_agente_snmp(sys_descr => kernel_airos, "#{dot11_fabricante}.7" => 'Ubiquiti Networks, Inc.')

      expect(classe).to eq(Devices::Ubiquiti)
    end

    [
      'NanoStation Loco M5', 'NanoLoco M5', 'Rocket 5AC Lite', 'Rocket M5', 'LiteAP AC', 'LiteBeam 5AC Gen2',
      'LBE-5AC-Gen2', 'LiteBeam AC 16 120', 'LiteBeam M5', 'LiteAP GPS', 'AirGrid M5', 'NanoBeam M5',
      'PowerBeam M5', 'NanoStation M5'
    ].each do |modelo|
      it "reconhece o #{modelo} só pelo modelo da interface sem fio" do
        simular_agente_snmp(sys_descr => kernel_airos, "#{dot11_modelo}.5" => modelo)

        expect(classe).to eq(Devices::Ubiquiti)
      end
    end

    it 'reconhece o rádio mesmo sem sysDescr preenchido' do
      simular_agente_snmp(sys_descr => '', '1.3.6.1.4.1.41112.1.4.1.1.4.1' => '5745')

      expect(classe).to eq(Devices::Ubiquiti)
    end
  end

  describe 'equipamentos desconhecidos' do
    {
      'switch TP-Link JetStream' => { '1.3.6.1.2.1.1.1.0' => 'JetStream 24-Port Gigabit L2 Managed Switch' },
      'OLT' => { '1.3.6.1.2.1.1.1.0' => 'AN5516-06' },
      'servidor Linux' => { '1.3.6.1.2.1.1.1.0' => 'Linux exemplo 6.1.0 x86_64' },
      'switch Ubiquiti com o sysObjectID dos rádios' => {
        '1.3.6.1.2.1.1.1.0' => 'EdgeSwitch 8XP, 2.1.0', '1.3.6.1.2.1.1.2.0' => SNMP::ObjectId.new('1.3.6.1.4.1.10002.1')
      },
      'EdgeRouter ou OLT Ubiquiti' => {
        '1.3.6.1.2.1.1.1.0' => 'EdgeOS v4.4.2', '1.3.6.1.4.1.41112.1.5.1.1.0' => 'UF-OLT'
      },
      'roteador sem fio de outro fabricante' => {
        '1.3.6.1.2.1.1.1.0' => 'Linux 5.4.137 mips',
        '1.2.840.10036.3.1.2.1.2.1' => 'Fabricante Exemplo', '1.2.840.10036.3.1.2.1.3.1' => 'Modelo Exemplo'
      }
    }.each do |equipamento, respostas|
      it "não reconhece #{equipamento}" do
        simular_agente_snmp(respostas)

        expect(classe).to be_nil
      end
    end

    %w[1.3.6.1.4.1.10002.1 1.3.6.1.4.1.41112 1.3.6.1.4.1.41112.1.5 1.3.6.1.4.1.41112.1.40].each do |oid|
      it "não reconhece só pelo sysObjectID #{oid}" do
        simular_agente_snmp(sys_descr => kernel_airos, sys_object_id => SNMP::ObjectId.new(oid))

        expect(classe).to be_nil
      end
    end

    it 'não reconhece quando o ramo airMAX só tem valor vazio' do
      simular_agente_snmp(sys_descr => kernel_airos, '1.3.6.1.4.1.41112.1.4.5.1.2.1' => '')

      expect(classe).to be_nil
    end

    it 'tolera bytes binários no sysDescr e na tabela da interface sem fio' do
      simular_agente_snmp(sys_descr => "Equipamento \xE7\xE3o".b, '1.2.840.10036.3.1.2.1.1.5' => "\xFC\xEC\xDA".b)

      expect(classe).to be_nil
    end

    it 'registra o sysDescr no log' do
      allow(Rails.logger).to receive(:warn)
      simular_agente_snmp(sys_descr => 'Equipamento Exemplo')

      classe

      expect(Rails.logger).to have_received(:warn).with(/não reconhecido em 192\.0\.2\.10: "Equipamento Exemplo"/)
    end
  end

  [SNMP::RequestTimeout, Errno::EHOSTUNREACH].each do |erro|
    it "retorna nil quando o equipamento não responde (#{erro})" do
      allow(SNMP::Manager).to receive(:open).and_raise(erro)

      expect(classe).to be_nil
    end

    it "retorna nil quando o equipamento para de responder depois do sysDescr (#{erro})" do
      agente = simular_agente_snmp(sys_descr => kernel_airos)
      allow(agente).to receive(:walk).and_raise(erro)

      expect(classe).to be_nil
    end
  end
end
