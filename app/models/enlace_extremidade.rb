# frozen_string_literal: true

# == Schema Information
#
# Table name: enlace_extremidades
#
#  id                  :bigint           not null, primary key
#  infraestrutura_type :string           not null
#  ip                  :inet
#  posicao             :integer          not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  enlace_id           :bigint           not null
#  infraestrutura_id   :bigint           not null
#
# Indexes
#
#  index_enlace_extremidades_on_enlace_id              (enlace_id)
#  index_enlace_extremidades_on_enlace_id_and_posicao  (enlace_id,posicao) UNIQUE
#  index_enlace_extremidades_on_infraestrutura         (infraestrutura_type,infraestrutura_id)
#
# Foreign Keys
#
#  fk_rails_...  (enlace_id => enlaces.id)
#
class EnlaceExtremidade < ApplicationRecord
  include Ransackable

  belongs_to :enlace, inverse_of: :extremidades
  belongs_to :infraestrutura, polymorphic: true
  # O equipamento físico continua cadastrado quando a ponta é excluída
  has_one :device, as: :deviceable, dependent: :nullify

  after_save :aplicar_dispositivo, if: :dispositivo_escolhido?

  enum :posicao, { A: 1, B: 2 }, prefix: true

  validates :posicao, presence: true, uniqueness: { scope: :enlace_id }
  validates :infraestrutura_type, inclusion: { in: %w[Servidor Ponto] }
  validate :device_nao_e_de_elemento_rede, if: :dispositivo_escolhido?

  RANSACK_ATTRIBUTES = %w[posicao].freeze
  RANSACK_ASSOCIATIONS = %w[infraestrutura].freeze

  def device_id
    return @device_id_escolhido.presence&.to_i if dispositivo_escolhido?

    device&.id
  end

  # O device que a ponta terá depois de salva. Não carrega a associação, para a
  # validação não deixar em memória um "sem device" que depois fica velho.
  def device_id_pretendido
    return device_id if dispositivo_escolhido?

    Device.where(deviceable: self).pick(:id) if persisted?
  end

  # Só guarda a escolha: o vínculo é gravado depois de a ponta ser salva, porque
  # antes disso ela não tem id e um formulário inválido não pode gravar nada.
  # Em branco ("Nenhum") desvincula o device atual.
  def device_id=(id)
    @device_id_escolhido = id.to_s
  end

  # Sem isto, o autosave do Enlace ignora uma ponta em que só o device mudou
  def changed_for_autosave?
    super || (dispositivo_escolhido? && device_id != device&.id)
  end

  def sinal_atual
    return nil if device&.signal.blank?

    "#{device.signal} dBm"
  end

  delegate :to_s, to: :infraestrutura

  private

  def dispositivo_escolhido?
    !@device_id_escolhido.nil?
  end

  def device_nao_e_de_elemento_rede
    errors.add(:device_id, :indisponivel) if Device.exists?(id: device_id, deviceable_type: 'ElementoRede')
  end

  def aplicar_dispositivo
    novo_id = device_id
    @device_id_escolhido = nil
    # Consulta o banco: ao trocar os devices entre as pontas, o que está em memória fica velho
    atual = Device.find_by(deviceable: self)

    if atual&.id != novo_id
      atual&.update!(deviceable: nil)
      Device.find(novo_id).update!(deviceable: self) if novo_id
    end
    reload_device
  end
end
