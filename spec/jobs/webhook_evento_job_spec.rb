# frozen_string_literal: true

require 'rails_helper'

RSpec.describe WebhookEventoJob do
  let(:webhook) { Webhook.create!(tipo: :autentique) }
  let(:contrato) { create(:contrato) }
  let(:link) { 'https://example.com/assinado.pdf' }
  let(:nome) { "Termo #{contrato.id}" }
  let(:corpo) do
    { 'documento' => { 'nome' => nome, 'created' => '2026-01-15 10:00:00' }, 'arquivo' => { 'assinado' => link } }
  end
  let(:evento) { WebhookEvento.create!(webhook: webhook, body: corpo) }

  def processar(registro = evento)
    described_class.perform_now(registro.id)
  end

  it 'anexa o documento assinado ao contrato e marca o evento como processado' do
    processar

    expect(contrato.reload.documentos).to eq(
      [{ 'data' => '2026-01-15 10:00:00', 'nome' => nome, 'link' => link }]
    )
    expect(evento.reload.processed_at).to be_present
  end

  it 'mantém os documentos anteriores, com o novo na frente' do
    anterior = { 'data' => '2025-01-01', 'nome' => 'Termo antigo', 'link' => 'https://example.com/antigo.pdf' }
    contrato.update!(documentos: [anterior])

    processar

    expect(contrato.reload.documentos.pluck('link')).to eq([link, anterior['link']])
  end

  it 'não repete o documento quando a notificação chega duas vezes' do
    processar
    segundo = WebhookEvento.create!(webhook: webhook, body: corpo)

    processar(segundo)

    expect(contrato.reload.documentos.size).to eq(1)
    expect(segundo.reload.processed_at).to be_present
  end

  it 'ignora um evento já processado' do
    evento.update!(processed_at: 1.day.ago)

    processar

    expect(contrato.reload.documentos).to be_blank
  end

  context 'quando o contrato não existe' do
    let(:nome) { 'Termo 999999' }

    it 'deixa o evento pendente' do
      processar

      expect(evento.reload.processed_at).to be_nil
    end
  end

  context 'sem o link do documento assinado' do
    let(:link) { nil }

    it 'deixa o evento pendente e não muda o contrato' do
      processar

      expect(evento.reload.processed_at).to be_nil
      expect(contrato.reload.documentos).to be_blank
    end
  end
end
