# frozen_string_literal: true

# == Schema Information
#
# Table name: elementos_rede
#
#  id          :bigint           not null, primary key
#  ativo       :boolean          default(TRUE), not null
#  gerenciavel :boolean          default(TRUE), not null
#  ip          :inet
#  ipv6        :inet
#  nome        :string           not null
#  observacoes :text
#  snmp_porta  :integer
#  snmp_versao :string
#  type        :string           not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#
# Nó da rede que não é Servidor nem Ponto. Só é gravado como uma das
# subclasses de TIPOS. O modelo do equipamento fica no Device, não aqui, e
# nenhuma senha (nem a comunidade SNMP) é guardada.
class ElementoRede < ApplicationRecord
  self.table_name = 'elementos_rede'

  TIPOS = %w[Switch Olt Roteador Radio].freeze
  VERSOES_SNMP = %w[1 2c 3].freeze

  include Ransackable

  # Declarado antes do device, para o bloqueio valer antes de desvinculá-lo
  has_many :enlace_extremidades, as: :infraestrutura, dependent: :restrict_with_error

  include Deviceable

  # Substitui o dependent: :destroy do Deviceable: o equipamento físico e seus
  # backups continuam cadastrados quando o nó é excluído
  has_one :device, as: :deviceable, dependent: :nullify

  normalizes :snmp_versao, with: ->(versao) { versao.strip.presence }

  validates :type, inclusion: { in: TIPOS }
  validates :nome, presence: true
  validates :snmp_versao, inclusion: { in: VERSOES_SNMP }, allow_nil: true
  validates :snmp_porta, numericality: { only_integer: true, in: 1..65_535 }, allow_nil: true

  RANSACK_ATTRIBUTES = %w[nome type ativo gerenciavel].freeze
  RANSACK_ASSOCIATIONS = %w[].freeze

  def to_s
    nome
  end
end
