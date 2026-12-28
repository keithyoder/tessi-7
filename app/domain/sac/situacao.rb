# frozen_string_literal: true

module Sac
  # O que a página pública pode mostrar e oferecer a quem está em uma conexão
  class Situacao
    attr_reader :conexao

    def initialize(conexao)
      @conexao = conexao
    end

    # :nao_identificada  nenhuma conexão, ou mais de uma
    # :suspensa          pode liberar
    # :usada             a liberação por uma das faturas já foi usada
    # :nao_aplicada      a liberação foi registrada, mas a conexão continua bloqueada
    # :sem_liberacao     bloqueio que a liberação não desfaz
    # :sem_fatura        bloqueada sem fatura vencida
    # :liberada          liberada temporariamente
    # :ativa             não está bloqueada
    def estado
      @estado ||= if conexao.nil?
                    :nao_identificada
                  elsif conexao.bloqueado?
                    estado_bloqueada
                  else
                    liberada_ate && faturas.any? ? :liberada : :ativa
                  end
    end

    def pode_liberar?
      estado == :suspensa
    end

    def primeiro_nome
      conexao&.pessoa&.nome.to_s[/[^[:space:]]+/]
    end

    # Faturas vencidas em aberto, da mais recente para a mais antiga
    def faturas
      @faturas ||= if contrato
                     contrato.faturas.em_aberto.where(vencimento: ...Date.current).order(vencimento: :desc).to_a
                   else
                     []
                   end
    end

    def liberada_ate
      contrato && contrato.excecoes.validas_para_desbloqueio.maximum(:valido_ate)
    end

    private

    # Não mostra dados de um contrato que está no nome de outra pessoa
    def contrato
      contrato = conexao&.contrato
      contrato if contrato && contrato.pessoa_id == conexao.pessoa_id
    end

    def estado_bloqueada
      return :sem_fatura if faturas.empty?
      return :sem_liberacao if liberacao_nao_se_aplica?
      return :nao_aplicada if contrato.excecoes.validas_para_desbloqueio.where.not(fatura_id: nil).exists?
      return :usada if liberacao_usada?

      # Sem atraso que justifique a suspensão, o bloqueio foi feito à mão
      contrato.suspender? ? :suspensa : :sem_liberacao
    end

    # A equipe pode substituir uma fatura (mudança de valor, por exemplo), e o mesmo débito ganha
    # outro id. Por isso também conta a liberação feita quando já havia esse atraso.
    def liberacao_usada?
      return true if Excecao.exists?(fatura_id: faturas.map(&:id))

      atraso_mais_antigo = faturas.last.vencimento + 1
      contrato.excecoes.Desbloqueio.where(usuario: LiberarService::USUARIO)
        .exists?(created_at: atraso_mais_antigo.beginning_of_day..)
    end

    def liberacao_nao_se_aplica?
      contrato.cancelamento.present? || !conexao.auto_bloqueio? || contrato.excecoes.validas_para_bloqueio.exists?
    end
  end
end
