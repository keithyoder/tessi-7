# frozen_string_literal: true

require 'rails_helper'

# Caracterização das linhas que a Conexao grava para o FreeRADIUS
RSpec.describe Conexao do
  context 'quando grava os atributos RADIUS' do
    let(:ponto_radio) { create(:ponto, :radio) }
    let(:ponto_fibra) { create(:ponto, :fibra) }
    # Maiúsculas e minúsculas misturadas: o MAC é gravado exatamente como digitado
    let(:mac) { '02:00:00:Ab:cD:01' }
    let(:atributos_da_conexao) { { usuario: 'cliente_teste', senha: 'segredo1', ip: '192.0.2.50', mac: mac } }

    before { allow(MTik).to receive(:command) }

    # Lidas direto das tabelas, sem cache de associação
    def verificar(conexao)
      ConexaoVerificarAtributo.where(conexao_id: conexao.id).pluck(:atributo, :op, :valor)
    end

    def enviar(conexao)
      ConexaoEnviarAtributo.where(conexao_id: conexao.id).pluck(:atributo, :op, :valor)
    end

    context 'com um ponto de rádio' do
      let!(:conexao) { create(:conexao, ponto: ponto_radio, **atributos_da_conexao) }

      it 'grava a senha e o ip do hotspot como verificação' do
        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Mikrotik-Host-Ip', '==', '192.0.2.50']
        )
      end

      it 'não grava atributos de resposta' do
        expect(enviar(conexao)).to be_empty
      end

      it 'atualiza o ip do hotspot quando o ip muda' do
        conexao.update!(ip: '192.0.2.51')

        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Mikrotik-Host-Ip', '==', '192.0.2.51']
        )
      end

      it 'atualiza a senha quando ela muda' do
        conexao.update!(senha: 'segredo2')

        expect(verificar(conexao)).to include(['Cleartext-Password', ':=', 'segredo2'])
      end

      it 'recria a linha da senha quando só o usuário muda' do
        ConexaoVerificarAtributo.where(conexao_id: conexao.id, atributo: 'Cleartext-Password').delete_all

        conexao.update!(usuario: 'cliente_renomeado')

        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Mikrotik-Host-Ip', '==', '192.0.2.50']
        )
      end

      it 'troca as linhas pelas de fibra quando a conexão muda para um ponto de fibra' do
        conexao.update!(ponto: ponto_fibra)

        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Calling-Station-Id', '==', mac]
        )
        expect(enviar(conexao)).to contain_exactly(['Framed-IP-Address', ':=', '192.0.2.50'])
      end
    end

    context 'com um ponto de fibra' do
      let!(:conexao) { create(:conexao, ponto: ponto_fibra, **atributos_da_conexao) }

      it 'grava a senha e o MAC como verificação' do
        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Calling-Station-Id', '==', mac]
        )
      end

      it 'envia o ip fixo na resposta' do
        expect(enviar(conexao)).to contain_exactly(['Framed-IP-Address', ':=', '192.0.2.50'])
      end

      it 'atualiza o Calling-Station-Id quando o MAC muda' do
        conexao.update!(mac: '02:00:00:eF:Ab:02')

        expect(verificar(conexao)).to include(['Calling-Station-Id', '==', '02:00:00:eF:Ab:02'])
      end

      it 'atualiza o ip da resposta quando o ip muda' do
        conexao.update!(ip: '192.0.2.51')

        expect(enviar(conexao)).to contain_exactly(['Framed-IP-Address', ':=', '192.0.2.51'])
      end

      it 'troca as linhas pelas de rádio quando a conexão muda para um ponto de rádio' do
        conexao.update!(ponto: ponto_radio)

        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Mikrotik-Host-Ip', '==', '192.0.2.50']
        )
        expect(enviar(conexao)).to be_empty
      end
    end

    context 'com velocidade própria' do
      let(:velocidade) { '5M/20M' }
      let!(:conexao) { create(:conexao, ponto: ponto_radio, velocidade: velocidade, **atributos_da_conexao) }

      it 'envia o Mikrotik-Rate-Limit' do
        expect(enviar(conexao)).to contain_exactly(['Mikrotik-Rate-Limit', '=', '5M/20M'])
      end

      it 'atualiza o limite quando a velocidade muda' do
        conexao.update!(velocidade: '10M/50M')

        expect(enviar(conexao)).to contain_exactly(['Mikrotik-Rate-Limit', '=', '10M/50M'])
      end

      it 'remove o limite quando a velocidade é apagada' do
        conexao.update!(velocidade: '')

        expect(enviar(conexao)).to be_empty
      end
    end

    context 'quando as linhas foram apagadas e a conexão é integrada' do
      def integrar_sem_linhas(ponto)
        conexao = create(:conexao, ponto: ponto, velocidade: '5M/20M', **atributos_da_conexao)
        ConexaoVerificarAtributo.where(conexao_id: conexao.id).delete_all
        ConexaoEnviarAtributo.where(conexao_id: conexao.id).delete_all

        described_class.find(conexao.id).integrar
        conexao
      end

      it 'em rádio recria a senha, o ip do hotspot e o limite de velocidade' do
        conexao = integrar_sem_linhas(ponto_radio)

        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Mikrotik-Host-Ip', '==', '192.0.2.50']
        )
        expect(enviar(conexao)).to contain_exactly(['Mikrotik-Rate-Limit', '=', '5M/20M'])
      end

      it 'em fibra recria a senha, o MAC, o ip fixo e o limite de velocidade' do
        conexao = integrar_sem_linhas(ponto_fibra)

        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Calling-Station-Id', '==', mac]
        )
        expect(enviar(conexao)).to contain_exactly(
          ['Framed-IP-Address', ':=', '192.0.2.50'],
          ['Mikrotik-Rate-Limit', '=', '5M/20M']
        )
      end
    end

    context 'sem ip' do
      let(:rejeicao) { ['Auth-Type', ':=', 'Reject'] }

      it 'em rádio recusa a autenticação' do
        conexao = create(:conexao, ponto: ponto_radio, **atributos_da_conexao, ip: nil)

        expect(verificar(conexao)).to contain_exactly(['Cleartext-Password', ':=', 'segredo1'], rejeicao)
      end

      it 'em rádio recusa a autenticação quando o ip é removido' do
        conexao = create(:conexao, ponto: ponto_radio, **atributos_da_conexao)

        conexao.update!(ip: nil)

        expect(verificar(conexao)).to contain_exactly(['Cleartext-Password', ':=', 'segredo1'], rejeicao)
      end

      it 'em rádio volta a autenticar quando recebe um ip' do
        conexao = create(:conexao, ponto: ponto_radio, **atributos_da_conexao, ip: nil)

        conexao.update!(ip: '192.0.2.50')

        expect(verificar(conexao)).to include(['Mikrotik-Host-Ip', '==', '192.0.2.50'])
        expect(verificar(conexao)).not_to include(rejeicao)
      end

      it 'deixa de recusar quando a conexão sem ip passa para fibra' do
        conexao = create(:conexao, ponto: ponto_radio, **atributos_da_conexao, ip: nil)

        conexao.update!(ponto: ponto_fibra)

        expect(verificar(conexao)).not_to include(rejeicao)
      end

      it 'em fibra não envia ip' do
        conexao = create(:conexao, ponto: ponto_fibra, **atributos_da_conexao, ip: nil)

        expect(enviar(conexao)).to be_empty
      end

      it 'em fibra apaga o ip enviado quando ele é removido' do
        conexao = create(:conexao, ponto: ponto_fibra, **atributos_da_conexao)

        conexao.update!(ip: nil)

        expect(enviar(conexao)).to be_empty
      end
    end

    context 'quando a tecnologia do ponto muda' do
      let!(:conexao) { create(:conexao, ponto: ponto_radio, **atributos_da_conexao) }

      before { ponto_radio.update!(tecnologia: :Fibra) }

      it 'reescreve as linhas das conexões' do
        expect(verificar(conexao)).to contain_exactly(
          ['Cleartext-Password', ':=', 'segredo1'],
          ['Calling-Station-Id', '==', mac]
        )
        expect(enviar(conexao)).to contain_exactly(['Framed-IP-Address', ':=', '192.0.2.50'])
      end
    end
  end
end
