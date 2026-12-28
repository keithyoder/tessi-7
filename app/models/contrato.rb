# frozen_string_literal: true

# == Schema Information
#
# Table name: contratos
#
#  id                      :bigint           not null, primary key
#  adesao                  :date
#  billing_bairro          :string
#  billing_cep             :string
#  billing_cidade          :string
#  billing_cpf             :string
#  billing_endereco        :string
#  billing_endereco_numero :string
#  billing_estado          :string
#  billing_nome_completo   :string
#  cancelamento            :date
#  cartao_parcial          :string
#  descricao_personalizada :string
#  dia_vencimento          :integer
#  documentos              :jsonb
#  emite_nf                :boolean          default(TRUE)
#  numero_conexoes         :integer          default(1)
#  parcelas_instalacao     :integer
#  prazo_meses             :integer          default(12)
#  primeiro_vencimento     :date
#  status                  :integer
#  valor_instalacao        :decimal(8, 2)
#  valor_personalizado     :decimal(8, 2)
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  pagamento_perfil_id     :bigint
#  pessoa_id               :bigint           not null
#  plano_id                :bigint           not null
#  recorrencia_id          :string
#
# Indexes
#
#  index_contratos_on_pagamento_perfil_id  (pagamento_perfil_id)
#  index_contratos_on_pessoa_id            (pessoa_id)
#  index_contratos_on_plano_id             (plano_id)
#
# Foreign Keys
#
#  fk_rails_...  (pagamento_perfil_id => pagamento_perfis.id)
#  fk_rails_...  (pessoa_id => pessoas.id)
#  fk_rails_...  (plano_id => planos.id)
#
class Contrato < ApplicationRecord
  include Ransackable

  belongs_to :pessoa
  belongs_to :plano
  belongs_to :pagamento_perfil
  has_many :faturas, dependent: :restrict_with_error
  has_many :conexoes, dependent: :restrict_with_error
  has_many :excecoes, dependent: :delete_all

  # --------------------
  # SCOPES
  # --------------------
  scope :disponiveis, lambda {
    where(id: Contrato.select('contratos.id')
      .left_joins(:conexoes)
      .group('contratos.id')
      .having('count(conexoes.*) < contratos.numero_conexoes'))
  }

  scope :ativos, -> { where(cancelamento: nil) }

  scope :suspendiveis, lambda {
    includes(:pessoa)
      .joins(:conexoes, :faturas)
      .where(
        conexoes: { bloqueado: false },
        faturas: { liquidacao: nil, cancelamento: nil }
      )
      .where(faturas: { vencimento: ...(Date.current - 15) })
      .distinct
  }

  scope :liberaveis, lambda {
    joins(:conexoes)
      .joins("LEFT OUTER JOIN faturas ON contratos.id = faturas.contrato_id AND faturas.cancelamento IS NULL AND liquidacao IS NULL AND vencimento < '#{Date.current - 15}'")
      .where(
        cancelamento: nil,
        conexoes: { bloqueado: true }
      )
      .group('contratos.id')
      .having('count(faturas.*) = 0')
      .distinct
  }

  scope :cancelaveis, lambda {
    joins(:pessoa, :faturas, :plano)
      .where(faturas: { liquidacao: nil, cancelamento: nil })
      .where(faturas: { vencimento: ...(Date.current - 1) })
      .group('contratos.id, pessoas.id, planos.id')
      .having('COUNT(faturas.*) > 4')
      .ativos
  }

  scope :renovaveis, lambda {
    joins(:pessoa, :plano)
      .joins("LEFT JOIN faturas ON contratos.id = faturas.contrato_id AND faturas.periodo_fim > '#{15.days.from_now}'")
      .group('contratos.id', 'pessoas.id', 'planos.id')
      .having('COUNT(faturas.*) = 0')
      .ativos
  }

  scope :fisica, -> { joins(:pessoa).where('pessoas.tipo = 1') }
  scope :juridica, -> { joins(:pessoa).where('pessoas.tipo = 2') }
  scope :novos_por_mes, ->(mes) { where("date_trunc('month', adesao) = ?", mes) }

  scope :sem_conexao, lambda {
    joins(:pessoa, :plano)
      .left_outer_joins(:conexoes)
      .group('contratos.id', 'pessoas.id', 'planos.id')
      .having('COUNT(conexoes.*) = 0')
      .ativos
  }

  RANSACK_ATTRIBUTES = %w[dia_vencimento].freeze
  RANSACK_ASSOCIATIONS = %w[pessoa].freeze

  # --------------------
  # CALLBACKS
  # --------------------
  after_create :gerar_faturas_iniciais
  before_destroy :verificar_exclusao, prepend: true
  after_save :after_save

  # --------------------
  # MÉTODOS PÚBLICOS
  # --------------------
  # Faturas em aberto vencidas há `dias` dias ou mais, pela data de Brasília
  def faturas_em_atraso(dias)
    prazo = Date.current - dias
    faturas.select { |f| f.liquidacao.nil? && f.cancelamento.nil? && f.vencimento <= prazo }.count
  end

  def contrato_e_nome
    "#{id} - #{pessoa.nome}"
  end

  def pix_automatico
    return if recorrencia_id.blank?

    Efi::PixAutomatico.new(self)
  end

  def suspender?
    (faturas_em_atraso(15).positive? && excecoes.validas_para_desbloqueio.none?) || excecoes.validas_para_bloqueio.any?
  end

  def atualizar_conexoes
    suspenso = suspender?
    atraso = faturas_em_atraso(5).positive?
    conexoes.each do |conexao|
      next unless conexao.auto_bloqueio?

      conexao.update!(
        bloqueado: suspenso,
        inadimplente: atraso
      )
    rescue StandardError => e
      Rails.logger.error(
        "atualizar_conexoes: erro ao atualizar conexao ##{conexao.id} " \
        "no contrato ##{id} — #{e.message}"
      )
    end
  end

  # Meses cobertos pelas faturas em aberto que ainda vão vencer
  def meses_a_vencer
    faturas.a_vencer.sum { |fatura| meses_cobertos(fatura) }
  end

  def mensalidade
    valor_personalizado || plano.mensalidade
  end

  # Valor da instalação a somar na fatura de número `parcela`
  def valor_parcela_instalacao(parcela)
    return 0 if parcela > parcelas_instalacao.to_i

    (valor_instalacao / parcelas_instalacao).round(2)
  end

  def mensalidade_com_desconto
    mensalidade - plano.desconto
  end

  def descricao
    descricao_personalizada.presence || plano.nome
  end

  def ultima_fatura_paga
    @ultima_fatura_paga ||= faturas.pagas.order(:vencimento).last
  end

  def primeira_fatura_em_aberto
    @primeira_fatura_em_aberto ||= faturas.em_aberto.order(:vencimento).first
  end

  def pagou_trocado?
    return false unless ultima_fatura_paga && primeira_fatura_em_aberto

    ultima_fatura_paga.vencimento > primeira_fatura_em_aberto.vencimento
  end

  def self.to_csv
    headers = %i[ID Assinante Plano Adesão Cancelamento]
    CSV.generate(headers: true) do |csv|
      csv << headers

      find_each do |contrato|
        csv << [
          contrato.id,
          contrato.pessoa.nome,
          contrato.plano.nome,
          contrato.adesao,
          contrato.cancelamento
        ]
      end
    end
  end

  def vincular_documento(id)
    require 'autentique'

    documento = Autentique::Client.query(
      Autentique.resgatar_documento,
      variables: { id: id }
    ).original_hash['data']['document']
    documentos_array = documentos.presence || []
    update(
      documentos: documentos_array + [
        {
          'data' => documento['created_at'],
          'nome' => documento['name'],
          'link' => documento['files']['signed']
        }
      ]
    )
  end

  def endereco_instalacao_diferente?
    conexoes.any? { |conexao| conexao.logradouro.present? }
  end

  def enderecos
    if conexoes.empty?
      return ["#{pessoa.endereco} - #{pessoa.logradouro.bairro.nome_cidade_uf} - #{pessoa.logradouro.cep}"]
    end

    conexoes.map do |conexao|
      if conexao.logradouro.present?
        "#{conexao.logradouro.nome} - #{conexao.logradouro.bairro.nome_cidade_uf} - #{conexao.logradouro.cep}"
      else
        "#{pessoa.endereco} - #{pessoa.logradouro.bairro.nome_cidade_uf} - #{pessoa.logradouro.cep}"
      end
    end
  end

  # --------------------
  # MÉTODOS PRIVADOS
  # --------------------
  private

  def meses_cobertos(fatura)
    [((fatura.periodo_fim - fatura.periodo_inicio).to_i / 30.44).round, 1].max
  end

  def gerar_faturas_iniciais
    gerar_parcial_inicial if periodo_inicial_parcial?

    Faturas::GerarService.call(
      contrato: self,
      quantidade: periodo_inicial_parcial? ? prazo_meses - 1 : prazo_meses,
      meses_por_fatura: 1
    )
  end

  def periodo_inicial_parcial?
    (adesao + 1.day) != (primeiro_vencimento - 1.month)
  end

  def gerar_parcial_inicial
    inicio = adesao + 1.day
    fracao = Faturas::PeriodoUtilizado.call(inicio: inicio, fim: primeiro_vencimento)
    # A instalação não é proporcional: a parcela entra inteira
    valor  = (mensalidade * fracao).round(2) + valor_parcela_instalacao(1)

    faturas.create!(
      periodo_inicio: inicio,
      periodo_fim: primeiro_vencimento,
      vencimento: primeiro_vencimento,
      vencimento_original: primeiro_vencimento,
      valor: valor,
      valor_original: valor,
      parcela: 1,
      nossonumero: (pagamento_perfil.proximo_nosso_numero + 1).to_s,
      pagamento_perfil: pagamento_perfil
    )
  end

  def verificar_exclusao
    return if faturas.registradas.none? && faturas.pagas.none?

    errors.add(:base, 'Não pode excluir um contrato que tem faturas pagas ou boletos registrados')
    throw :abort
  end

  def after_save
    verificar_cancelamento if saved_change_to_cancelamento?
    # Na criação as faturas já são geradas por gerar_faturas_iniciais
    return if previously_new_record?

    alterar_forma_pagamento if saved_change_to_pagamento_perfil_id? || saved_change_to_dia_vencimento?
  end

  def verificar_cancelamento
    return if cancelamento.blank?

    Contratos::CancelamentoService.call(
      contrato: self,
      data_cancelamento: cancelamento
    )
  end

  def alterar_forma_pagamento
    removidas = faturas.a_vencer.nao_registradas.to_a.each(&:destroy)
    return if removidas.empty?

    # Repõe somente os meses removidos, sem estender o prazo do contrato
    Faturas::GerarService.call(contrato: self, quantidade: removidas.sum { |fatura| meses_cobertos(fatura) })
  end
end
