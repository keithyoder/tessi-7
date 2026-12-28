# frozen_string_literal: true

module Faturas
  # Indica, pelos próprios pagamentos, se já dá para suspender clientes em atraso no dia.
  #
  # Pix cai na hora. Boleto é confirmado em lotes, em dias úteis: o das 7h traz os pagos da
  # tarde até a meia-noite do último dia útil. O lote de hoje mostra que essa confirmação
  # chegou; o de ontem, que os bancos estavam funcionando e que os pagamentos de um fim de
  # semana ou feriado já entraram. Por isso não há lista de feriados nem regra de dia da semana.
  class ConfirmacaoBancaria
    HORA_DE_CORTE = 9
    BANCO_EFI = 364
    MINIMO_HOJE = 10
    MINIMO_ONTEM = 3

    def initialize(dia = Date.current)
      @dia = dia
    end

    # Antes da hora de corte o lote do dia pode estar sendo processado
    def confirmada?
      Time.current >= corte(@dia) && hoje >= minimo_hoje && ontem >= minimo_ontem
    end

    def resumo
      "pagamentos confirmados até as #{HORA_DE_CORTE}h: hoje #{hoje} (mínimo #{minimo_hoje}), " \
        "ontem #{ontem} (mínimo #{minimo_ontem})"
    end

    def hoje
      @hoje ||= pagamentos_de_dias_anteriores(@dia)
    end

    def ontem
      @ontem ||= pagamentos_de_dias_anteriores(@dia - 1)
    end

    private

    # Faturas Efí cujo retorno é do dia e chegou antes da hora de corte, pagas antes do dia
    def pagamentos_de_dias_anteriores(dia)
      Fatura.joins(:pagamento_perfil, :retorno)
        .where(pagamento_perfis: { banco: BANCO_EFI })
        .where(retornos: { data: dia, created_at: ...corte(dia) })
        .where(liquidacao: ...dia)
        .count
    end

    def corte(dia)
      dia.in_time_zone.change(hour: HORA_DE_CORTE)
    end

    def minimo_hoje
      minimo(Setting.suspensao_minimo_hoje, MINIMO_HOJE)
    end

    def minimo_ontem
      minimo(Setting.suspensao_minimo_ontem, MINIMO_ONTEM)
    end

    # Em branco ou zero não desliga a trava
    def minimo(configurado, padrao)
      configurado.to_i.positive? ? configurado.to_i : padrao
    end
  end
end
