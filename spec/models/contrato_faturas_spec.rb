# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Contrato do
  include ActiveSupport::Testing::TimeHelpers

  before { travel_to Date.new(2026, 1, 25) }

  let(:contrato) do
    any_contrato(
      pessoa: any_pessoa_fisica, plano: any_plano(mensalidade: 100.0), adesao: Date.new(2026, 1, 25),
      prazo_meses: 12, primeiro_vencimento: Date.new(2026, 2, 10), dia_vencimento: 10,
      pagamento_perfil: any_pagamento_perfil, parcelas_instalacao: 0, valor_personalizado: nil, cancelamento: nil
    )
  end

  describe 'faturas de um contrato novo' do
    let(:faturas) { contrato.faturas.order(:vencimento).to_a }

    it 'gera uma fatura por mês do prazo' do
      expect(faturas.size).to eq(12)
    end

    it 'mantém a primeira fatura proporcional' do
      expect(faturas.first).to have_attributes(periodo_inicio: Date.new(2026, 1, 26), valor: be < 100)
    end

    it 'não repete o nosso número' do
      expect(faturas.map(&:nossonumero).uniq.size).to eq(faturas.size)
    end
  end

  context 'com instalação parcelada' do
    before { contrato_parcelado }

    let(:contrato_parcelado) do
      any_contrato(
        pessoa: any_pessoa_fisica, plano: any_plano(mensalidade: 100.0), adesao: Date.new(2026, 1, 25),
        prazo_meses: 12, primeiro_vencimento: Date.new(2026, 2, 10), dia_vencimento: 10,
        pagamento_perfil: any_pagamento_perfil, parcelas_instalacao: 4, valor_instalacao: 400.0,
        valor_personalizado: nil, cancelamento: nil
      )
    end

    let(:valores) { contrato_parcelado.faturas.order(:vencimento).map { |fatura| fatura.valor.to_f } }

    it 'soma a parcela inteira à primeira fatura proporcional' do
      expect(valores.first).to eq(148.39)
    end

    it 'cobra as parcelas somente nas primeiras faturas' do
      expect(valores.drop(1)).to eq(([200.0] * 3) + ([100.0] * 8))
    end
  end

  context 'quando muda o dia de vencimento' do
    it 'repõe apenas as faturas removidas' do
      contrato
      travel_to Date.new(2026, 5, 20)

      expect { contrato.update!(dia_vencimento: 15) }.not_to(change { contrato.faturas.count })
    end
  end
end
