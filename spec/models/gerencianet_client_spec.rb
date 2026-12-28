# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GerencianetClient do
  describe '.processar_webhook' do
    let(:webhook) { Webhook.create!(tipo: :gerencianet) }
    let(:perfil) { create(:pagamento_perfil, banco: 364) }
    let(:contrato) { contrato_sem_faturas(perfil: perfil) }
    let(:fatura) { fatura_para(contrato, vencimento: Date.new(2026, 3, 1)) }

    def notificar(horario)
      viajar_para(horario)
      pagamento = { 'value' => 10_000, 'received_by_bank_at' => '2026-03-02' }
      notificacao = instance_double(Efi::Notification, payload: { 'code' => 200 }, pago: pagamento, fatura: fatura,
                                                       registro: nil, cancelado: nil, baixado: nil, identificado: nil)
      allow(Efi::Notification).to receive(:new).and_return(notificacao)
      evento = WebhookEvento.create!(webhook: webhook, body: { 'notification' => 'token' })
      described_class.processar_webhook(evento)
      evento.reload
    end

    it 'não conta uma notificação repetida como nova confirmação' do
      notificar('2026-03-02 07:05')
      retorno = fatura.reload.retorno

      repetido = notificar('2026-03-08 08:00')

      expect(fatura.reload.retorno).to eq(retorno)
      expect(Retorno.where(data: Date.new(2026, 3, 8))).to be_empty
      expect(repetido.processed_at).to be_present
    end
  end

  describe '.criar_boleto' do
    let(:webhook) { Webhook.create!(tipo: :gerencianet) }
    let(:perfil) do
      create(:pagamento_perfil, banco: 364, tipo: 'API', client_id: 'id', client_secret: 'segredo')
    end
    let(:contrato) { create(:contrato, pagamento_perfil: perfil, pessoa: any_pessoa_fisica, plano: any_plano) }
    let(:fatura) { contrato.faturas.first }
    let(:cliente) { Class.new { def createOneStepCharge(*); end }.new } # rubocop:disable Naming/MethodName

    before do
      webhook
      allow(SdkRubyApisEfi).to receive(:new).and_return(cliente)
      allow(cliente).to receive(:createOneStepCharge).and_return({ 'code' => 500 })
    end

    it 'registra o endereço de notificação no servidor erp7' do
      described_class.criar_boleto(fatura)

      expect(cliente).to have_received(:createOneStepCharge) do |args|
        expect(args[:body][:metadata][:notification_url]).to eq("https://erp7.tessi.com.br/webhooks/#{webhook.token}")
      end
    end
  end
end
