# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Enlace do
  let(:servidor) { create(:servidor, nome: 'Concentrador Alfa', ip: '192.0.2.1') }
  let(:ponto) { create(:ponto, nome: 'Setor Beta', ip: '192.0.2.2', servidor: servidor) }
  let(:enlace) { create(:enlace, infraestrutura_a: servidor, infraestrutura_b: ponto) }

  def device_na_ponta(extremidade, classe: Devices::Ubiquiti, **atributos)
    classe.create!(deviceable: extremidade, **atributos)
    enlace.reload
  end

  describe 'factory' do
    it 'cria um enlace de rádio com as duas pontas' do
      expect(enlace.reload).to have_attributes(tecnologia: 'Radio', fibra_cor: nil)
      expect(enlace.ponta_a.infraestrutura).to eq(servidor)
      expect(enlace.ponta_b.infraestrutura).to eq(ponto)
      expect(enlace.extremidades.size).to eq(2)
    end

    it 'cria um enlace de fibra' do
      expect(create(:enlace, :fibra).reload).to have_attributes(tecnologia: 'Fibra', fibra_cor: 'verde')
    end

    it 'cria as duas infraestruturas quando nenhuma é informada' do
      padrao = create(:enlace).reload

      expect(padrao.ponta_a.infraestrutura).to be_a(Servidor)
      expect(padrao.ponta_b.infraestrutura).to be_a(Ponto)
    end
  end

  describe 'validações' do
    def erros_de(registro)
      registro.validate
      registro.errors
    end

    it 'exige a tecnologia' do
      enlace.tecnologia = nil

      expect(erros_de(enlace)).to be_of_kind(:tecnologia, :blank)
    end

    it 'recusa uma tecnologia desconhecida' do
      expect { enlace.tecnologia = 'Cabo' }.to raise_error(ArgumentError)
    end

    it 'aceita capacidade em branco' do
      enlace.capacidade_bytes = nil

      expect(enlace).to be_valid
    end

    it 'aceita capacidade positiva' do
      enlace.capacidade_bytes = 1

      expect(enlace).to be_valid
    end

    [0, -1].each do |capacidade|
      it "recusa capacidade #{capacidade}" do
        enlace.capacidade_bytes = capacidade

        expect(erros_de(enlace)).to be_of_kind(:capacidade_bytes, :greater_than)
      end
    end

    describe 'quantidade de extremidades' do
      let(:mensagem) { 'um enlace precisa ter exatamente duas extremidades' }

      [[], %i[A], %i[A B A]].each do |posicoes|
        it "recusa #{posicoes.size} extremidades" do
          novo = build(:enlace, posicoes: [])
          posicoes.each { |posicao| novo.extremidades.build(posicao: posicao, infraestrutura: servidor) }

          expect(erros_de(novo)[:base]).to include(mensagem)
        end
      end

      it 'não conta extremidades marcadas para remoção' do
        enlace.ponta_b.mark_for_destruction

        expect(erros_de(enlace)[:base]).to eq([mensagem])
      end

      it 'recusa posições repetidas em um enlace novo' do
        novo = build(:enlace, posicoes: [])
        2.times { novo.extremidades.build(posicao: :A, infraestrutura: servidor) }

        expect(erros_de(novo)[:base]).to eq(['as duas pontas precisam ter posições diferentes'])
      end

      it 'recusa o mesmo device nas duas pontas' do
        device = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:09')
        novo = build(:enlace)
        novo.extremidades.each { |ponta| ponta.device_id = device.id }

        expect(erros_de(novo)[:base]).to eq(['o mesmo equipamento não pode estar nas duas pontas'])
      end
    end

    describe 'campo que não se aplica à tecnologia' do
      it 'apaga a cor da fibra em um enlace de rádio' do
        enlace.update!(canal: '36', fibra_cor: 'azul')

        expect(enlace.reload).to have_attributes(canal: '36', fibra_cor: nil)
      end

      it 'apaga o canal em um enlace de fibra' do
        enlace.update!(tecnologia: :Fibra, canal: '36', fibra_cor: 'azul')

        expect(enlace.reload).to have_attributes(canal: nil, fibra_cor: 'azul')
      end
    end
  end

  describe '#to_s' do
    it 'mostra a infraestrutura da ponta A e depois a da ponta B' do
      expect(enlace.reload.to_s).to eq('Concentrador Alfa ↔ Setor Beta')
    end

    it 'segue a posição, e não a ordem de criação' do
      invertido = build(:enlace, posicoes: [])
      invertido.extremidades.build(posicao: :B, infraestrutura: ponto)
      invertido.extremidades.build(posicao: :A, infraestrutura: servidor)
      invertido.save!

      expect(invertido.reload.to_s).to eq('Concentrador Alfa ↔ Setor Beta')
    end

    it 'deixa o lado vazio quando não há extremidade' do
      expect(described_class.new.to_s).to eq(' ↔ ')
    end
  end

  # Todas as leituras "atuais" vêm somente do device da ponta A
  describe 'leituras sem device na ponta A' do
    before do
      device_na_ponta(enlace.ponta_b, ssid: 'rede-b', frequencia: '5200', canal_tamanho: 20,
                                      distancia: 500, tx_rate: 1_000_000, rx_rate: 1_000_000)
    end

    %i[canal_atual ssid_atual distancia_atual taxa_atual].each do |leitura|
      it "##{leitura} é nil, mesmo com dados na ponta B" do
        expect(enlace.public_send(leitura)).to be_nil
      end
    end
  end

  describe '#canal_atual' do
    it 'junta frequência e largura do canal' do
      device_na_ponta(enlace.ponta_a, frequencia: '5180', canal_tamanho: 40)

      expect(enlace.canal_atual).to eq('5180 MHz (40)')
    end

    it 'mostra só a frequência quando não há largura' do
      device_na_ponta(enlace.ponta_a, frequencia: '5180')

      expect(enlace.canal_atual).to eq('5180 MHz')
    end

    it 'é nil sem frequência' do
      device_na_ponta(enlace.ponta_a, canal_tamanho: 40)

      expect(enlace.canal_atual).to be_nil
    end

    it 'ignora o canal cadastrado no enlace' do
      enlace.update!(canal: '36')

      expect(enlace.canal_atual).to be_nil
    end
  end

  describe '#ssid_atual' do
    it 'é o ssid do device' do
      device_na_ponta(enlace.ponta_a, ssid: 'ptp-exemplo')

      expect(enlace.ssid_atual).to eq('ptp-exemplo')
    end

    it 'é nil quando o device não informa ssid' do
      device_na_ponta(enlace.ponta_a)

      expect(enlace.ssid_atual).to be_nil
    end
  end

  describe '#distancia_atual' do
    {
      999.4 => '999 m',
      999.5 => '1000 m',
      1000 => '1.0 km',
      12_345 => '12.35 km',
      0 => '0 m'
    }.each do |metros, texto|
      it "mostra #{metros} como #{texto}" do
        device_na_ponta(enlace.ponta_a, distancia: metros)

        expect(enlace.distancia_atual).to eq(texto)
      end
    end

    it 'é nil sem distância' do
      device_na_ponta(enlace.ponta_a)

      expect(enlace.distancia_atual).to be_nil
    end

    it 'aceita a distância gravada como texto' do
      device_na_ponta(enlace.ponta_a, classe: Devices::AirFiberLegado, distancia: '1500')

      expect(enlace.distancia_atual).to eq('1.5 km')
    end
  end

  describe '#taxa_atual' do
    it 'converte bps em Mbps arredondados, TX antes de RX' do
      device_na_ponta(enlace.ponta_a, tx_rate: 866_700_000, rx_rate: 650_200_000)

      expect(enlace.taxa_atual).to eq('867 Mbps / 650 Mbps')
    end

    it 'mostra um traço quando falta RX' do
      device_na_ponta(enlace.ponta_a, tx_rate: 300_000_000)

      expect(enlace.taxa_atual).to eq('300 Mbps / —')
    end

    it 'mostra um traço quando falta TX' do
      device_na_ponta(enlace.ponta_a, rx_rate: 300_000_000)

      expect(enlace.taxa_atual).to eq('— / 300 Mbps')
    end

    it 'é nil sem nenhuma das taxas' do
      device_na_ponta(enlace.ponta_a)

      expect(enlace.taxa_atual).to be_nil
    end

    it 'é nil para um tipo de device que não coleta taxas' do
      device_na_ponta(enlace.ponta_a, classe: Devices::Mikrotik)

      expect(enlace.taxa_atual).to be_nil
    end
  end

  describe '#capacidade_formatada' do
    { nil => nil, 100_000_000 => '100 Mb', 1_500_000 => '1.5 Mb', 1_000_000_000 => '1 Gb',
      2_345_000_000 => '2.35 Gb' }.each do |bytes, texto|
      it "mostra #{bytes.inspect} como #{texto.inspect}" do
        expect(described_class.new(capacidade_bytes: bytes).capacidade_formatada).to eq(texto)
      end
    end
  end

  describe '#sinal_normal_formatado' do
    it 'acrescenta a unidade' do
      expect(described_class.new(sinal_normal: -55.5).sinal_normal_formatado).to eq('-55.5 dBm')
    end

    it 'é nil sem sinal cadastrado' do
      expect(described_class.new.sinal_normal_formatado).to be_nil
    end
  end

  describe 'exclusão' do
    it 'exclui as extremidades e mantém os devices, sem vínculo' do
      device_na_ponta(enlace.ponta_a)
      device = Device.last

      expect { enlace.destroy }.to change(EnlaceExtremidade, :count).by(-2)
      expect(device.reload).to have_attributes(deviceable_type: nil, deviceable_id: nil)
    end
  end
end
