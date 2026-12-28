# frozen_string_literal: true

class SuspensaoAutomaticaJob < ApplicationJob
  queue_as :default

  # As faturas são lidas contrato a contrato, sem pré-carga: a execução é demorada, e um
  # pagamento que chegue durante ela não pode ser ignorado.
  def perform
    Contrato.ativos.find_each(batch_size: 100, &:atualizar_conexoes)
  end
end
