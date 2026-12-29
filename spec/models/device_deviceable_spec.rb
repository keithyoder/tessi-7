# frozen_string_literal: true

require 'rails_helper'

# Caracterização de Device#name, #ip e #servidor_nome para cada tipo de dono
RSpec.describe Device do
  let(:servidor) { create(:servidor, nome: 'Concentrador Alfa', ip: '192.0.2.1') }
  let(:ponto) { create(:ponto, nome: 'Torre Beta', ip: '192.0.2.10', servidor: servidor) }

  def device_de(dono)
    described_class.find(create(:ubiquiti_device, deviceable: dono).id)
  end

  # Os enlaces exigem exatamente duas extremidades; o device fica na extremidade pedida
  def extremidade_de(infraestrutura, posicao: :A, ip: '192.0.2.20')
    outra_posicao = posicao == :A ? :B : :A
    outra = create(:servidor, nome: 'Concentrador da Outra Ponta', ip: '192.0.2.2')
    enlace = Enlace.create!(
      tecnologia: :Radio,
      extremidades: [
        EnlaceExtremidade.new(posicao: posicao, infraestrutura: infraestrutura, ip: ip),
        EnlaceExtremidade.new(posicao: outra_posicao, infraestrutura: outra)
      ]
    )
    enlace.extremidades.find { |e| e.posicao == posicao.to_s }
  end

  context 'com um Servidor como dono' do
    subject(:device) { device_de(servidor) }

    it 'usa o nome, o ip e o próprio nome como nome do servidor' do
      expect(device).to have_attributes(name: 'Concentrador Alfa', ip: '192.0.2.1', servidor_nome: 'Concentrador Alfa')
    end
  end

  context 'com um Ponto como dono' do
    subject(:device) { device_de(ponto) }

    it 'usa o nome e o ip do ponto e o nome do servidor do ponto' do
      expect(device).to have_attributes(name: 'Torre Beta', ip: '192.0.2.10', servidor_nome: 'Concentrador Alfa')
    end
  end

  context 'com uma Conexao como dona' do
    let(:pessoa) { create(:pessoa, :fisica, nome: 'Cliente Fictício') }
    let(:conexao) do
      create(:conexao, pessoa: pessoa, ponto: ponto, ip: '192.0.2.30', observacao: 'Galpão dos fundos')
    end

    it 'junta o nome da pessoa com os 10 primeiros caracteres da observação' do
      expect(device_de(conexao)).to have_attributes(
        name: 'Cliente Fictício Galpão dos', ip: '192.0.2.30', servidor_nome: 'Concentrador Alfa'
      )
    end

    it 'usa só o nome da pessoa quando não há observação' do
      conexao.update!(observacao: nil)

      expect(device_de(conexao).name).to eq('Cliente Fictício')
    end

    it 'devolve ip vazio quando a conexão não tem ip' do
      conexao.update!(ip: nil)

      expect(device_de(conexao).ip).to eq('')
    end
  end

  context 'com uma EnlaceExtremidade como dona' do
    it 'com um Servidor na ponta, usa o nome dele e o ip da extremidade' do
      device = device_de(extremidade_de(servidor))

      expect(device).to have_attributes(
        name: 'Enlace: Concentrador Alfa (A)', ip: '192.0.2.20', servidor_nome: 'Concentrador Alfa'
      )
    end

    it 'com um Ponto na ponta, usa o nome do ponto e o servidor do ponto' do
      device = device_de(extremidade_de(ponto, posicao: :B))

      expect(device).to have_attributes(
        name: 'Enlace: Torre Beta (B)', ip: '192.0.2.20', servidor_nome: 'Concentrador Alfa'
      )
    end

    it 'devolve ip vazio quando a extremidade não tem ip, sem usar o da infraestrutura' do
      device = device_de(extremidade_de(ponto, ip: nil))

      expect(device.ip).to eq('')
    end
  end

  context 'sem dono' do
    subject(:device) { device_de(nil) }

    it 'não tem nome nem nome de servidor' do
      expect(device).to have_attributes(name: nil, servidor_nome: nil)
    end

    it 'levanta NoMethodError ao pedir o ip' do
      expect { device.ip }.to raise_error(NoMethodError)
    end
  end
end
