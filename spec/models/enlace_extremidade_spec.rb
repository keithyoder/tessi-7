# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EnlaceExtremidade do
  let(:servidor) { create(:servidor, nome: 'Concentrador Alfa', ip: '192.0.2.1') }
  let(:enlace) { create(:enlace, infraestrutura_a: servidor) }
  let(:extremidade) { enlace.ponta_a }

  def erros_de(registro)
    registro.validate
    registro.errors
  end

  describe 'factory' do
    it 'cria sozinha um enlace válido com a outra ponta' do
      nova = create(:enlace_extremidade, infraestrutura: servidor)

      expect(nova.enlace.reload.extremidades.map(&:posicao)).to contain_exactly('A', 'B')
      expect(nova.enlace.ponta_a).to eq(nova)
    end

    it 'aceita a posição B' do
      nova = create(:enlace_extremidade, posicao: :B)

      expect(nova.enlace.reload.ponta_b).to eq(nova)
      expect(nova.enlace.extremidades.size).to eq(2)
    end
  end

  describe 'validações' do
    it 'exige o enlace' do
      extremidade.enlace = nil

      expect(erros_de(extremidade)).to be_of_kind(:enlace, :blank)
    end

    it 'exige a infraestrutura' do
      extremidade.infraestrutura = nil

      expect(erros_de(extremidade)).to be_of_kind(:infraestrutura, :blank)
    end

    it 'exige a posição' do
      extremidade.posicao = nil

      expect(erros_de(extremidade)).to be_of_kind(:posicao, :blank)
    end

    it 'não repete a posição dentro do mesmo enlace' do
      ponta_b = enlace.ponta_b
      ponta_b.posicao = :A

      expect(erros_de(ponta_b)).to be_of_kind(:posicao, :taken)
    end

    it 'permite a mesma posição em enlaces diferentes' do
      enlace
      outra = create(:enlace).ponta_a

      expect(outra).to be_valid
    end

    it 'aceita um Ponto como infraestrutura' do
      extremidade.infraestrutura = create(:ponto, servidor: servidor)

      expect(extremidade).to be_valid
    end

    it 'recusa outro tipo de infraestrutura' do
      extremidade.infraestrutura = create(:equipamento)

      expect(erros_de(extremidade)).to be_of_kind(:infraestrutura_type, :inclusion)
    end

    it 'não exige IP' do
      extremidade.ip = nil

      expect(extremidade).to be_valid
    end
  end

  describe '#to_s' do
    it 'é o da infraestrutura' do
      expect(extremidade.to_s).to eq('Concentrador Alfa')
    end
  end

  describe '#sinal_atual' do
    it 'é o sinal do device em dBm' do
      Devices::Ubiquiti.create!(deviceable: extremidade, signal: -58)

      expect(extremidade.reload.sinal_atual).to eq('-58 dBm')
    end

    it 'é nil sem device' do
      expect(extremidade.sinal_atual).to be_nil
    end

    it 'é nil quando o device não informa sinal' do
      Devices::Ubiquiti.create!(deviceable: extremidade)

      expect(extremidade.reload.sinal_atual).to be_nil
    end
  end

  # Vale para uma extremidade já salva. Na criação do enlace o vínculo se perde:
  # ver a spec de requisição de POST /enlaces.
  describe '#device_id=' do
    let(:device) { Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01') }

    it 'vincula o device imediatamente' do
      extremidade.device_id = device.id.to_s

      expect(device.reload.deviceable).to eq(extremidade)
      expect(extremidade.device_id).to eq(device.id)
    end

    # Comportamento atual: não há como desvincular um device por este atributo
    ['', nil].each do |vazio|
      it "mantém o vínculo quando recebe #{vazio.inspect}" do
        extremidade.device_id = device.id

        extremidade.device_id = vazio

        expect(device.reload.deviceable).to eq(extremidade)
      end
    end

    # Comportamento atual, provavelmente um defeito: o device anterior não é
    # desvinculado e o índice único de devices recusa o segundo.
    it 'não troca um device já vinculado por outro' do
      extremidade.device_id = device.id
      outro = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:02')

      expect { extremidade.device_id = outro.id }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
