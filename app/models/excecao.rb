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
#
# Indexes
#
#  index_excecoes_on_contrato_id  (contrato_id)
#
# Foreign Keys
#
#  fk_rails_...  (contrato_id => contratos.id)
#
class Excecao < ApplicationRecord
  belongs_to :contrato
  enum :tipo, { Bloqueio: 1, Desbloqueio: 2 }
  # Vale do momento em que é criada até o fim do dia `valido_ate`, no calendário de Brasília
  scope :vigentes, -> { where(valido_ate: Date.current..) }
  scope :validas_para_desbloqueio, -> { vigentes.where(tipo: :Desbloqueio) }
  scope :validas_para_bloqueio, -> { vigentes.where(tipo: :Bloqueio) }
end
