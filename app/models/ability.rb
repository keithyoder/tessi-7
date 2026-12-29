# frozen_string_literal: true

class Ability
  include CanCan::Ability

  def initialize(user)
    return if user.blank?

    general_permissions(user) if user.atendente?

    if user.admin?
      admin_permissions
    elsif user.tecnico_n1?
      tecnico_n1_permissions
    elsif user.tecnico_n2?
      tecnico_n2_permissions
    elsif user.financeiro_n1?
      financeiro_n1_permissions
    elsif user.financeiro_n2?
      financeiro_n2_permissions
    end
  end

  private

  # Common permissions for all users with a role
  def general_permissions(user)
    can :read, :all
    can :manage, :diagnostico
    cannot :read, NfcomNota
    cannot :read, :faturamento
    can :suspenso, Conexao
    can %i[boletos renovar], Contrato
    can %i[update liquidacao boleto], Fatura

    # Only allow encerrar on Atendimento assigned to the user and not closed
    can :encerrar, Atendimento, responsavel_id: user.id, fechamento: nil

    can :mapa, Servidor
    can %i[create update], [Bairro, Logradouro, Conexao, Pessoa, Os, Atendimento, AtendimentoDetalhe]
    can :create, Excecao
    can :update, Os, fechamento: nil
  end

  # Admin permissions
  def admin_permissions
    can :manage, :all
    cannot %i[destroy create], Estado
    cannot :emitir_nfcom, Fatura do |fatura|
      !fatura.gerar_nota?
    end
    cannot :encerrar, Atendimento do |atendimento|
      atendimento.fechamento.present?
    end
  end

  # Level 1 technician
  def tecnico_n1_permissions
    can :update, FibraCaixa
    can %i[create update], Conexao
    can :download, DeviceBackup
  end

  # Level 2 technician
  def tecnico_n2_permissions
    can :update, [Cidade, Ponto, Servidor]
    can %i[create update], [FibraRede, FibraCaixa, IpRede, Conexao, Equipamento, Enlace]
    can :manage, ElementoRede
    can :destroy, Conexao
    can %i[backup backups], Servidor
    can :download, DeviceBackup
  end

  # Level 1 financial
  def financeiro_n1_permissions
    can %i[update liquidacao], Fatura
  end

  # Level 2 financial
  def financeiro_n2_permissions
    can :update, Cidade
    can :destroy, Conexao
    can %i[update liquidacao estornar cancelar], Fatura
    can :emitir_nfcom, Fatura, &:gerar_nota?
    can :read, :faturamento
    can %i[create update], [Retorno, Contrato]
    can %i[destroy pendencias trocado assinar], Contrato
    can :create, ContratoTermo
    can :remessa, PagamentoPerfil
    can %i[read index competencia], NfcomNota
  end
end
