# frozen_string_literal: true

module Contratos
  # Trata o webhook da Autentique: anexa ao contrato o link do documento
  # assinado. O contrato é identificado pelo número no nome do documento
  # ("Termo 123").
  #
  # O evento só é marcado como processado quando o documento é anexado, para
  # que nenhum se perca: os demais continuam pendentes e podem ser
  # reprocessados com WebhookEventoJob.
  class DocumentoAssinadoService
    def self.call(evento:)
      new(evento).call
    end

    def initialize(evento)
      @evento = evento
    end

    def call
      return if evento.processed_at.present?
      return pendente('sem link do documento assinado') if link.blank?
      return pendente('contrato não encontrado') if contrato.nil?

      anexar
    end

    private

    attr_reader :evento

    def anexar
      # o lock evita que dois eventos do mesmo contrato se sobrescrevam
      contrato.with_lock do
        anexados = Array(contrato.documentos)
        # o mais recente vem primeiro: é o que a página do contrato mostra
        contrato.update!(documentos: [novo_documento, *anexados]) if anexados.none? { |doc| doc['link'] == link }
        evento.update!(processed_at: Time.current)
      end
    end

    def novo_documento
      { 'data' => documento['created'], 'nome' => documento['nome'], 'link' => link }
    end

    def documento
      evento.body['documento'] || {}
    end

    def link
      evento.body.dig('arquivo', 'assinado')
    end

    def contrato
      return @contrato if defined?(@contrato)

      @contrato = Contrato.find_by(id: documento['nome'].to_s[/\d+/])
    end

    def pendente(motivo)
      Rails.logger.warn("[Autentique] evento ##{evento.id} continua pendente: #{motivo}")
    end
  end
end
