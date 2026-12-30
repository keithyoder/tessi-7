# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AcessoMikrotik::Verificacao do
  subject(:resultado) { described_class.new(servidor, credencial: credencial).call }

  let(:servidor) { create(:servidor, ip: '192.0.2.1') }
  let(:credencial) { AcessoMikrotik.credencial('erp_teste', 'segredo', 'ambiente') }
  let(:politica) { 'ftp,read,write,api,!ssh' }

  before do
    allow(MTik).to receive(:command) do |argumentos|
      if argumentos[:command].first == '/user/print'
        [[{ '!re' => nil, 'group' => 'erp' }]]
      else
        [[{ '!re' => nil, 'policy' => politica }]]
      end
    end
  end

  it { is_expected.to be_ok }

  context 'quando falta permissão' do
    let(:politica) { 'read,api,!write,!ftp' }

    it { expect(resultado).to have_attributes(situacao: :sem_permissao, detalhe: 'write, ftp') }
  end

  it 'informa o login recusado, sem tentar o cadastro' do
    allow(MTik).to receive(:command).and_raise(MTik::Error, 'Login failed: invalid user name or password (6)')

    expect(resultado.situacao).to eq(:login_recusado)
    expect(MTik).to have_received(:command).once
  end

  it 'informa a falha de conexão' do
    allow(MTik).to receive(:command).and_raise(Errno::EHOSTUNREACH)

    expect(resultado.situacao).to eq(:falha)
  end
end
