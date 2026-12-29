# frozen_string_literal: true

class WebhookEventoJob < ApplicationJob
  queue_as :default

  def perform(evento_id)
    evento = WebhookEvento.find(evento_id)
    Rails.logger.info "Processando evento #{evento.id} de tipo #{evento&.webhook&.tipo}"
    case evento&.webhook&.tipo
    when 'gerencianet'
      GerencianetClient.processar_webhook(evento)
    when 'autentique'
      Contratos::DocumentoAssinadoService.call(evento: evento)
    end
  end
end
