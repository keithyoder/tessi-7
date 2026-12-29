# frozen_string_literal: true

# == Schema Information
#
# Table name: devices
#
#  id              :bigint           not null, primary key
#  deviceable_type :string
#  firmware        :string
#  last_seen_at    :datetime
#  mac             :string
#  properties      :jsonb
#  senha           :string
#  type            :string           not null
#  usuario         :string
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  deviceable_id   :bigint
#  equipamento_id  :bigint
#
# Indexes
#
#  index_devices_on_deviceable                         (deviceable_type,deviceable_id)
#  index_devices_on_deviceable_type_and_deviceable_id  (deviceable_type,deviceable_id) UNIQUE
#  index_devices_on_equipamento_id                     (equipamento_id)
#  index_devices_on_mac                                (mac)
#  index_devices_on_properties                         (properties) USING gin
#  index_devices_on_type                               (type)
#
# Foreign Keys
#
#  fk_rails_...  (equipamento_id => equipamentos.id)
#
class Device < ApplicationRecord
  belongs_to :deviceable, polymorphic: true, optional: true
  belongs_to :equipamento, optional: true
  has_many :backups, class_name: 'DeviceBackup', dependent: :destroy

  scope :unlinked, -> { where(deviceable_id: nil) }

  # Em branco vira NULL, senão a unicidade recusaria o segundo device sem MAC
  normalizes :mac, with: ->(mac) { mac.presence }

  validates :deviceable_type, inclusion: { in: %w[Ponto Conexao EnlaceExtremidade Servidor ElementoRede] },
                              allow_nil: true
  validates :mac, uniqueness: true, allow_nil: true

  # Leituras de telemetria — subclasses que ainda não implementaram coleta
  # (ex.: SNMP) devem responder nil em vez de levantar NoMethodError.
  # Subclasses com store_accessor :properties, ... sobrescrevem estes.
  def signal = nil
  def noise = nil
  def conectados = nil
  def ssid = nil
  def frequencia = nil
  def canal_tamanho = nil
  def distancia = nil
  def tx_rate = nil
  def rx_rate = nil

  def ip
    return if deviceable.nil?

    deviceable.ip.to_s
  end

  def name
    case deviceable
    when Servidor, Ponto, ElementoRede then deviceable.nome
    when Conexao then "#{deviceable.pessoa.nome} #{deviceable.observacao.to_s.first(10)}".strip
    when EnlaceExtremidade then "Enlace: #{deviceable.infraestrutura} (#{deviceable.posicao})"
    end
  end

  # nil quando o dono (ou o nó na ponta do enlace) não pertence a um Servidor
  def servidor_nome
    dono = deviceable.is_a?(EnlaceExtremidade) ? deviceable.infraestrutura : deviceable

    case dono
    when Servidor then dono.nome
    when Ponto then dono.servidor.nome
    when Conexao then dono.ponto.servidor.nome
    end
  end

  def ap?
    deviceable_type == 'Ponto'
  end

  def concentrador?
    deviceable_type == 'Servidor'
  end

  def effective_user
    usuario.presence || default_user
  end

  def effective_password
    senha.presence || default_password
  end

  def label_for_select
    # Sem MAC, o número distingue dois equipamentos do mesmo modelo
    [mac || "Device ##{id}", equipamento&.modelo].compact.join(' · ')
  end

  private

  def default_user = 'admin'
  def default_password = nil
end
