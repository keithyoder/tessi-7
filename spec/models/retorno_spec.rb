# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Retorno do
  describe '#processar' do
    let(:retorno) { create(:retorno, pagamento_perfil: create(:pagamento_perfil, banco: 33)) }
    let(:contrato) { contrato_sem_faturas(perfil: retorno.pagamento_perfil) }
    let!(:fatura) { fatura_para(contrato, vencimento: Date.current, nossonumero: '1234') }
    let(:linha) do
      instance_double(
        Brcobranca::Retorno::Cnab240::Santander,
        data_ocorrencia: Date.current.strftime('%d%m%Y'), nosso_numero: +'000012340',
        codigo_ocorrencia: '06', valor_recebido: '10000', juros_mora: '0',
        banco_recebedor: '33', agencia_recebedora_com_dv: '12345'
      )
    end

    before do
      allow(retorno).to receive_messages(verificar_header: true, carregar_arquivo: [linha])
      # Há retornos de ontem, condição que antes disparava a suspensão
      create_list(:retorno, 2, data: Date.current - 1)
    end

    it 'liquida a fatura sem disparar a suspensão' do
      expect { retorno.processar }.not_to have_enqueued_job(SuspensaoAutomaticaJob)
      expect(fatura.reload.liquidacao).to eq(Date.current)
    end
  end
end
