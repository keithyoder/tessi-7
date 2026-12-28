# frozen_string_literal: true

# == Schema Information
#
# Table name: excecoes
#
#  id          :bigint           not null, primary key
#  tipo        :integer
#  usuario     :string
#  valido_ate  :date
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  contrato_id :bigint
#  fatura_id   :bigint
#
# Indexes
#
#  index_excecoes_on_contrato_id  (contrato_id)
#  index_excecoes_on_fatura_id    (fatura_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (contrato_id => contratos.id)
#  fk_rails_...  (fatura_id => faturas.id) ON DELETE => nullify
#
class Excecao < ApplicationRecord
  include Ransackable

  RANSACK_ATTRIBUTES = %w[tipo valido_ate].freeze
  RANSACK_ASSOCIATIONS = %w[contrato].freeze

  belongs_to :contrato
  # Preenchida quando o próprio cliente libera a conexão pela página /sac
  belongs_to :fatura, optional: true
  enum :tipo, { Bloqueio: 1, Desbloqueio: 2 }
  # Vale do momento em que é criada até o fim do dia `valido_ate`, no calendário de Brasília
  scope :vigentes, -> { where(valido_ate: Date.current..) }
  scope :expiradas, -> { where(valido_ate: ...Date.current).or(where(valido_ate: nil)) }
  scope :validas_para_desbloqueio, -> { vigentes.where(tipo: :Desbloqueio) }
  scope :validas_para_bloqueio, -> { vigentes.where(tipo: :Bloqueio) }
end
