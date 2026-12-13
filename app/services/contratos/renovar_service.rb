# frozen_string_literal: true

module Contratos
  # Serviço para renovar um contrato gerando as faturas de um novo prazo.
  #
  # Gera faturas para mais `contrato.prazo_meses` meses, a partir do vencimento
  # da última fatura existente, em blocos de `meses_por_fatura` meses.
  # Não gera nada se as faturas em aberto já cobrem um prazo inteiro.
  #
  # Uso típico:
  #
  #   contrato = Contrato.find(1)
  #   Contratos::RenovarService.new(contrato: contrato, meses_por_fatura: 3).call
  #
  # Isso irá gerar as faturas de um novo prazo em blocos de 3 meses.
  #
  class RenovarService
    attr_reader :contrato, :meses_por_fatura

    # Inicializa o serviço
    #
    # @param contrato [Contrato] contrato a ser renovado
    # @param meses_por_fatura [Integer] quantidade de meses cobertos por cada fatura (default: 1)
    def initialize(contrato:, meses_por_fatura: 1)
      @contrato = contrato
      @meses_por_fatura = meses_por_fatura.to_i.positive? ? meses_por_fatura.to_i : 1
    end

    # Executa a renovação do contrato
    #
    # @return [Array<Fatura>, nil] faturas geradas ou nil se o prazo já está coberto
    def call
      validar_contrato!
      return if contrato.meses_em_aberto >= contrato.prazo_meses

      Faturas::GerarService.call(
        contrato: contrato,
        quantidade: (contrato.prazo_meses.to_f / meses_por_fatura).ceil,
        meses_por_fatura: meses_por_fatura
      )
    end

    private

    def validar_contrato!
      raise ArgumentError, 'Contrato deve ter data de adesão' if contrato.adesao.blank?

      if contrato.prazo_meses.blank? || contrato.prazo_meses <= 0
        raise ArgumentError,
              'Contrato deve ter prazo em meses'
      end
      raise ArgumentError, 'Contrato deve ter pagamento_perfil' if contrato.pagamento_perfil.blank?

      raise ArgumentError, 'Contrato não pode ser cancelado' if contrato.cancelamento.present?
    end
  end
end
