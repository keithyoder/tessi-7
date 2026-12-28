# frozen_string_literal: true

# Execução diária da suspensão (config/schedule.yml). Só altera as conexões se os pagamentos
# confirmarem que os bancos funcionaram (ver Faturas::ConfirmacaoBancaria).
#
# Para suspender depois de conferir à mão, sem essa trava: SuspensaoAutomaticaJob.perform_now
class SuspensaoAgendadaJob < ApplicationJob
  queue_as :default

  def perform
    confirmacao = Faturas::ConfirmacaoBancaria.new

    if confirmacao.confirmada?
      Rails.logger.info "SuspensaoAgendadaJob: executando a suspensão — #{confirmacao.resumo}"
      SuspensaoAutomaticaJob.perform_now
    else
      Rails.logger.warn "SuspensaoAgendadaJob: suspensão não executada — #{confirmacao.resumo}"
    end
  end
end
