# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Conexoes::IdentificarPorEnderecoService do
  subject(:resultado) { described_class.call(endereco) }

  let(:ponto) { create(:ponto) }

  def conexao(**atributos)
    create(:conexao, ponto: ponto, **atributos)
  end

  context 'com um endereço IPv4' do
    let!(:cliente) { conexao(ip: '192.0.2.10') }
    let(:endereco) { '192.0.2.10' }

    it { is_expected.to eq(cliente) }

    context 'quando vem mapeado em IPv6' do
      let(:endereco) { '::ffff:192.0.2.10' }

      it { is_expected.to eq(cliente) }
    end

    context 'quando há mais de uma conexão com o mesmo IP' do
      before { conexao(ip: '192.0.2.10') }

      it { is_expected.to be_nil }
    end

    context 'sem conexão correspondente' do
      let(:endereco) { '192.0.2.11' }

      it { is_expected.to be_nil }
    end
  end

  context 'com um endereço IPv6' do
    let!(:cliente) { conexao(ip: '192.0.2.20', ipv6: '2001:db8:0:100::/56') }
    let(:endereco) { '2001:db8:0:1ff::abcd' }

    before { conexao(ip: '192.0.2.21', ipv6: '2001:db8:0:200::/56') }

    it('identifica pelo prefixo delegado') { is_expected.to eq(cliente) }

    context 'quando está fora dos prefixos' do
      let(:endereco) { '2001:db8:0:300::1' }

      it { is_expected.to be_nil }
    end

    context 'quando há um prefixo mais específico' do
      let!(:especifica) { conexao(ip: '192.0.2.22', ipv6: '2001:db8:0:1ff::/64') }

      it { is_expected.to eq(especifica) }
    end

    context 'quando duas conexões têm o mesmo prefixo' do
      before { conexao(ip: '192.0.2.23', ipv6: '2001:db8:0:100::/56') }

      it { is_expected.to be_nil }
    end

    context 'quando o prefixo cadastrado é amplo demais' do
      let(:endereco) { '2001:db8:ffff::1' }

      before { conexao(ip: '192.0.2.24', ipv6: '2001:db8::/32') }

      it { is_expected.to be_nil }
    end
  end

  ['', nil, 'desconhecido', '192.0.2.0/24', 'fe80::1%eth0'].each do |invalido|
    context "com o valor #{invalido.inspect}" do
      let(:endereco) { invalido }

      it { is_expected.to be_nil }
    end
  end
end
