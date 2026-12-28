# frozen_string_literal: true

module Sac
  # Libera a conexão até o fim do dia seguinte, uma única vez por fatura vencida.
  # Retorna false quando a liberação não é permitida.
  class LiberarService
    USUARIO = 'SAC'

    def self.call(conexao)
      new(conexao).call
    end

    def initialize(conexao)
      @conexao = conexao
    end

    def call
      return false unless @conexao&.contrato_id && registrar

      # Fora da transação: desconecta o cliente no roteador, para reconectar já liberado
      Contrato.find(@conexao.contrato_id).atualizar_conexoes
      true
    end

    private

    # O bloqueio da linha do contrato põe em fila os pedidos simultâneos; o índice único de
    # `excecoes.fatura_id` recusa a segunda liberação mesmo assim.
    def registrar
      Contrato.transaction(requires_new: true) do
        Contrato.lock.find(@conexao.contrato_id)
        situacao = Situacao.new(Conexao.find(@conexao.id))
        next false unless situacao.pode_liberar?

        situacao.faturas.each { |fatura| criar_excecao(fatura) }
        true
      end
    rescue ActiveRecord::RecordNotUnique
      false
    end

    def criar_excecao(fatura)
      Excecao.create!(
        contrato_id: fatura.contrato_id, fatura: fatura, tipo: :Desbloqueio,
        valido_ate: Date.current + 1, usuario: USUARIO
      )
    end
  end
end
