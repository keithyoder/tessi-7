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

    it 'não desconecta a sessão ao salvar' do
      conexao.update!(ponto: ponto_novo)

      expect(chamadas).to be_empty
    end

    it 'passa a chamar o servidor do novo ponto' do
      conexao.update!(ponto: ponto_novo)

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

  context 'quando não há sessão ativa' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor) }
    let(:resposta_print) { [[{ '!done' => nil }]] }

    it 'ainda assim envia o remove, com o id vazio' do
      conexao.desconectar

      expect(chamadas.last[:command]).to eq(['/ip/hotspot/active/remove', '=.id='])
    end
  end

  context 'quando o roteador recusa a conexão' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor) }

    before { allow(MTik).to receive(:command).and_raise(Errno::ECONNREFUSED) }

    it 'não levanta erro' do
      expect { conexao.desconectar }.not_to raise_error
      expect(MTik).to have_received(:command).once
    end
  end

  context 'quando o servidor não tem credenciais' do
    let(:ponto) { create(:ponto, :radio, servidor: servidor) }

    before { servidor.update!(senha: nil) }

    it 'não chama o roteador e levanta NoMethodError' do
      expect { conexao.desconectar }.to raise_error(NoMethodError)
      expect(chamadas).to be_empty
    end
  end
end
