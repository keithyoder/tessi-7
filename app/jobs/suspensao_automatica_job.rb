# frozen_string_literal: true

class SuspensaoAutomaticaJob < ApplicationJob
  queue_as :default

  # As faturas são lidas contrato a contrato, sem pré-carga: a execução é demorada, e um
  # pagamento que chegue durante ela não pode ser ignorado.
  # Para na virada do dia: a trava da execução agendada só vale para o dia em que foi conferida.
  def perform
    dia = Date.current

    Contrato.ativos.find_each(batch_size: 100) do |contrato|
      break if Date.current != dia

      contrato.atualizar_conexoes
    end
  end
end
