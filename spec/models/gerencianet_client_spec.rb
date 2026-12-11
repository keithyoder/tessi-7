# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GerencianetClient do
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
