# frozen_string_literal: true

require 'rails_helper'

# Caracterização de qual roteador Conexao#desconectar chama, e com quais comandos
RSpec.describe Conexao, '#desconectar' do
  subject(:conexao) do
    create(:conexao, ponto: ponto, usuario: 'cliente_teste', ip: '192.0.2.50', mac: '02:00:00:00:00:01')
  end

  let(:servidor) do
    create(:servidor, ip: '192.0.2.1', usuario: 'api_alfa', senha: 'senha_alfa')
  end
  let(:outro_servidor) do
    create(:servidor, ip: '192.0.2.2', usuario: 'api_beta', senha: 'senha_beta')
  end
  let(:chamadas) { [] }
  let(:resposta_print) { [[{ '!re' => nil, '.id' => '*1A' }, { '!done' => nil }]] }

  before do
    outro_servidor
    allow(MTik).to receive(:command) do |argumentos|
      chamadas << argumentos
      argumentos[:command].first.end_with?('/print') ? resposta_print : [[{ '!done' => nil }]]
    end
  end

  def acesso_ao_roteador(comando, host: '192.0.2.1', user: 'api_alfa', pass: 'senha_alfa')
    { host: host, user: user, pass: pass, use_ssl: true, unencrypted_plaintext: true, command: comando }
  end

  context 'com um ponto de rádio (hotspot)' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor, ip: '192.0.2.10') }

    it 'remove a sessão do hotspot no servidor do ponto' do
      conexao.desconectar

      expect(chamadas).to eq(
        [
          acesso_ao_roteador(['/ip/hotspot/active/print', '?user=cliente_teste']),
          acesso_ao_roteador(['/ip/hotspot/active/remove', '=.id=*1A'])
        ]
      )
    end

    it 'usa as credenciais do Servidor, não as do device ligado a ele' do
      Devices::Mikrotik.create!(deviceable: servidor, usuario: 'api_device', senha: 'senha_device')

      conexao.desconectar

      expect(chamadas.map { |c| c.values_at(:host, :user, :pass) }.uniq).to eq([%w[192.0.2.1 api_alfa senha_alfa]])
    end
  end

  context 'com um ponto de fibra (PPPoE)' do
    let(:ponto) { create(:ponto, :fibra, servidor: servidor, ip: '192.0.2.11') }

    it 'remove a sessão PPPoE no servidor do ponto' do
      conexao.desconectar

      expect(chamadas).to eq(
        [
          acesso_ao_roteador(['/ppp/active/print', '=.proplist=.id', '?name=cliente_teste']),
          acesso_ao_roteador(['/ppp/active/remove', '=.id=*1A'])
        ]
      )
    end
  end

  context 'quando a conexão muda de ponto' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor) }
    let(:ponto_novo) { create(:ponto, :fibra, servidor: outro_servidor) }

    it 'desconecta a sessão no servidor e na tecnologia do ponto antigo' do
      conexao.update!(ponto: ponto_novo)

      expect(chamadas).to eq(
        [
          acesso_ao_roteador(['/ip/hotspot/active/print', '?user=cliente_teste']),
          acesso_ao_roteador(['/ip/hotspot/active/remove', '=.id=*1A'])
        ]
      )
    end

    it 'procura a sessão pelo usuário antigo quando o usuário também muda' do
      conexao.update!(ponto: ponto_novo, usuario: 'cliente_renomeado')

      expect(chamadas.first[:command]).to eq(['/ip/hotspot/active/print', '?user=cliente_teste'])
    end

    it 'passa a chamar o servidor do novo ponto' do
      conexao.update!(ponto: ponto_novo)
      chamadas.clear

      described_class.find(conexao.id).desconectar

      expect(chamadas.pluck(:host).uniq).to eq(['192.0.2.2'])
    end
  end

  context 'quando o plano muda' do
    let(:ponto) { create(:ponto, :fibra, servidor: servidor) }

    it 'desconecta a sessão no servidor do ponto' do
      conexao.update!(plano: create(:plano))

      expect(chamadas.map { |c| c[:command].first }).to eq(%w[/ppp/active/print /ppp/active/remove])
      expect(chamadas.pluck(:host).uniq).to eq(['192.0.2.1'])
    end
  end

  context 'quando o ponto e o plano mudam no mesmo salvamento' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor) }
    let(:ponto_novo) { create(:ponto, :fibra, servidor: outro_servidor) }

    it 'desconecta uma única vez, no roteador do ponto antigo' do
      expect(conexao.servidor).to eq(servidor)

      conexao.update!(ponto: ponto_novo, plano: create(:plano))

      expect(chamadas.pluck(:host).uniq).to eq(['192.0.2.1'])
      expect(chamadas.map { |c| c[:command].first }).to eq(%w[/ip/hotspot/active/print /ip/hotspot/active/remove])
    end
  end

  context 'quando a situação de inadimplência muda' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor) }

    it 'desconecta a sessão no servidor do ponto' do
      conexao.update!(inadimplente: true)

      expect(chamadas).to eq(
        [
          acesso_ao_roteador(['/ip/hotspot/active/print', '?user=cliente_teste']),
          acesso_ao_roteador(['/ip/hotspot/active/remove', '=.id=*1A'])
        ]
      )
    end
  end

  context 'quando o bloqueio muda' do
    let(:ponto) { create(:ponto, :fibra, servidor: servidor) }

    # O atendimento aberto no bloqueio usa a classificação 22 e o usuário 1, fixos no código
    before do
      create(:classificacao, id: 22)
      create(:user, :admin, id: 1)
    end

    it 'desconecta a sessão ao bloquear e de novo ao liberar' do
      conexao.update!(bloqueado: true)
      conexao.update!(bloqueado: false)

      sessao_removida = [
        acesso_ao_roteador(['/ppp/active/print', '=.proplist=.id', '?name=cliente_teste']),
        acesso_ao_roteador(['/ppp/active/remove', '=.id=*1A'])
      ]
      expect(chamadas).to eq(sessao_removida * 2)
    end
  end

  context 'quando não há sessão ativa' do
    let(:resposta_print) { [[{ '!done' => nil }]] }

    context 'com um ponto de rádio' do
      let(:ponto) { create(:ponto, :radio, servidor: servidor) }

      it 'não envia o remove' do
        conexao.desconectar

        expect(chamadas.map { |c| c[:command].first }).to eq(['/ip/hotspot/active/print'])
      end
    end

    context 'com um ponto de fibra' do
      let(:ponto) { create(:ponto, :fibra, servidor: servidor) }

      it 'não envia o remove' do
        conexao.desconectar

        expect(chamadas.map { |c| c[:command].first }).to eq(['/ppp/active/print'])
      end
    end
  end

  context 'quando o roteador não responde' do
    { radio: '/ip/hotspot/active/print', fibra: '/ppp/active/print' }.each do |tecnologia, comando|
      [
        Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ETIMEDOUT, Errno::ENETUNREACH, Errno::ECONNRESET,
        Errno::EPIPE, Errno::ENOTCONN, SocketError, IOError, EOFError, OpenSSL::SSL::SSLError, MTik::Error
      ].each do |erro|
        context "com #{erro} em um ponto de #{tecnologia}" do
          let(:ponto) { create(:ponto, tecnologia, servidor: servidor) }

          before do
            allow(MTik).to receive(:command) do |argumentos|
              chamadas << argumentos
              raise erro
            end
          end

          it 'não levanta erro e não tenta remover a sessão' do
            expect { conexao.desconectar }.not_to raise_error
            expect(chamadas.map { |c| c[:command].first }).to eq([comando])
          end

          it 'registra a falha no log' do
            allow(Rails.logger).to receive(:warn)

            conexao.desconectar

            expect(Rails.logger).to have_received(:warn).with(/Servidor #{servidor.id}: sessão não derrubada/)
          end
        end
      end
    end
  end

  context 'quando o servidor não tem credenciais' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor) }

    before { servidor.update!(senha: nil) }

    it 'não chama o roteador nem levanta erro' do
      expect { conexao.desconectar }.not_to raise_error
      expect(chamadas).to be_empty
    end
  end
end
