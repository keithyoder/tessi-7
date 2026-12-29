# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Enlace::ProvisionarDispositivosService do
  subject(:resultado) { described_class.new(enlace: enlace).call }

  let(:enlace) { create(:enlace) }
  let(:ponta_a) { enlace.ponta_a }
  let(:ponta_b) { enlace.ponta_b }
  # Resposta SNMP de cada IP: um Hash de leituras ou uma exceção
  let(:respostas) { {} }

  let(:classe_detectada) { Devices::Ubiquiti }

  before do
    allow(SNMP::Manager).to receive(:open).and_raise('SNMP real chamado em spec')
    allow(Devices::Detector).to receive(:resolve) { classe_detectada }
    allow(Devices::Ubiquiti::SnmpReader).to receive(:new) do |device|
      resposta = respostas.fetch(device.ip)
      leitor = instance_double(Devices::Ubiquiti::SnmpReader)
      if resposta.is_a?(Hash)
        allow(leitor).to receive(:coletar_informacoes).and_return(resposta)
      else
        allow(leitor).to receive(:coletar_informacoes).and_raise(resposta)
      end
      leitor
    end
  end

  def informar_ips(ip_a: '192.0.2.11', ip_b: '192.0.2.12')
    ponta_a.update!(ip: ip_a)
    ponta_b.update!(ip: ip_b)
  end

  context 'com um enlace de fibra' do
    let(:enlace) { create(:enlace, :fibra) }

    it 'levanta ArgumentError sem criar devices' do
      informar_ips

      expect { resultado }.to raise_error(ArgumentError, 'enlace precisa ser do tipo Radio')
      expect(Device.count).to eq(0)
    end
  end

  context 'sem IP nas pontas' do
    it 'ignora as duas sem criar devices' do
      expect(resultado.criados).to eq([])
      expect(resultado.ignorados).to eq(ponta_a => :sem_ip, ponta_b => :sem_ip)
      expect(resultado.algum_criado?).to be(false)
      expect(Device.count).to eq(0)
    end
  end

  context 'com as duas pontas respondendo' do
    before do
      informar_ips
      create(:equipamento, fabricante: 'Ubiquiti', modelo: 'Rocket M5')
      respostas['192.0.2.11'] = {
        mac: '02:00:00:00:00:0A', modelo: 'Rocket M5', firmware: 'XW.v6.3.0', ssid: 'ptp-exemplo',
        frequencia: '5180', canal_tamanho: '40', signal: '-55', noise: '-90', distancia: '1200',
        tx_rate: '150000000', rx_rate: '130000000', modo: 'ap', conectados: '1'
      }
      respostas['192.0.2.12'] = { mac: '02:00:00:00:00:0B' }
    end

    it 'cria um Devices::Ubiquiti em cada ponta' do
      expect(resultado.criados).to eq([ponta_a, ponta_b])
      expect(resultado.ignorados).to eq({})
      expect(resultado.algum_criado?).to be(true)
      expect(Device.order(:mac).pluck(:type, :deviceable_type, :deviceable_id)).to eq(
        [ponta_a, ponta_b].map { |ponta| ['Devices::Ubiquiti', 'EnlaceExtremidade', ponta.id] }
      )
    end

    it 'grava as leituras no device' do
      resultado

      device = ponta_a.reload.device
      expect(device).to have_attributes(
        mac: '02:00:00:00:00:0A', firmware: 'XW.v6.3.0', ssid: 'ptp-exemplo', frequencia: '5180',
        canal_tamanho: 40, signal: -55, noise: -90, distancia: 1200.0, tx_rate: 150_000_000,
        rx_rate: 130_000_000, modo: 'ap', conectados: 1
      )
      expect(device.equipamento.modelo).to eq('Rocket M5')
      expect(device.last_seen_at).to be_present
    end

    it 'atualiza os devices existentes sem contá-los como criados' do
      existente = Devices::Ubiquiti.create!(deviceable: ponta_a, mac: '02:00:00:00:00:0A', ssid: 'antigo')

      expect { resultado }.to change(Device, :count).by(1)
      expect(resultado.criados).to eq([ponta_b])
      expect(resultado.ignorados).to eq(ponta_a => :atualizado)
      expect(existente.reload.ssid).to eq('ptp-exemplo')
    end
  end

  [SNMP::RequestTimeout, Errno::EHOSTUNREACH].each do |erro|
    context "quando uma ponta falha com #{erro}" do
      before do
        informar_ips
        respostas['192.0.2.11'] = erro
        respostas['192.0.2.12'] = { mac: '02:00:00:00:00:0B' }
      end

      it 'marca a ponta como inacessível e segue com a outra' do
        expect(resultado.ignorados).to eq(ponta_a => :inacessivel)
        expect(resultado.criados).to eq([ponta_b])
        expect(Device.pluck(:deviceable_id)).to eq([ponta_b.id])
      end
    end
  end

  context 'quando o MAC já pertence a outro device' do
    before do
      informar_ips(ip_b: nil)
      Devices::Ubiquiti.create!(mac: '02:00:00:00:00:0A')
      respostas['192.0.2.11'] = { mac: '02:00:00:00:00:0A' }
    end

    it 'ignora a ponta como MAC duplicado' do
      expect { resultado }.not_to change(Device, :count)
      expect(resultado.ignorados).to eq(ponta_a => :mac_duplicado, ponta_b => :sem_ip)
      expect(resultado.criados).to eq([])
    end
  end

  context 'quando a ponta já tem um device Mikrotik' do
    before do
      informar_ips(ip_b: nil)
      Devices::Mikrotik.create!(deviceable: ponta_a)
    end

    it 'ignora a ponta como não suportada' do
      expect(resultado.ignorados).to eq(ponta_a => :nao_suportado, ponta_b => :sem_ip)
    end
  end

  context 'quando o equipamento não é reconhecido' do
    let(:classe_detectada) { nil }

    before { informar_ips }

    it 'não cria device' do
      expect { resultado }.not_to change(Device, :count)
      expect(resultado.ignorados).to eq(ponta_a => :nao_reconhecido, ponta_b => :nao_reconhecido)
    end
  end
end
