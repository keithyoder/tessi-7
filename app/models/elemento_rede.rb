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

  # Valor de device_id que cadastra um Devices::Generico junto com o nó
  NOVO_DEVICE = 'novo'

  include Ransackable

  # Antes das associações: um vínculo em andamento termina antes de o device ser desvinculado
  before_destroy :bloquear_registro

  # Declarado antes do device, para o bloqueio valer antes de desvinculá-lo
  has_many :enlace_extremidades, as: :infraestrutura, dependent: :restrict_with_error
  # O equipamento físico e seus backups continuam cadastrados quando o nó é excluído
  has_one :device, as: :deviceable, dependent: :nullify

  attr_accessor :novo_device_equipamento_id, :novo_device_mac

  normalizes :snmp_versao, with: ->(versao) { versao.strip.presence }

  validates :type, inclusion: { in: TIPOS }
  validates :nome, presence: true
  validates :snmp_versao, inclusion: { in: VERSOES_SNMP }, allow_nil: true
  validates :snmp_porta, numericality: { only_integer: true, in: 1..65_535 }, allow_nil: true
  validate :validar_enderecos
  validate :validar_device_escolhido, if: :device_escolhido?

  after_save :aplicar_device_escolhido, if: :device_escolhido?

  RANSACK_ATTRIBUTES = %w[nome type ativo gerenciavel ip_string ipv6_string].freeze
  RANSACK_ASSOCIATIONS = %w[].freeze

  # host() e não ::text, que acrescenta a máscara e faria "32" achar todos
  ransacker(:ip_string) { Arel.sql('host(elementos_rede.ip)') }
  ransacker(:ipv6_string) { Arel.sql('host(elementos_rede.ipv6)') }

  # As subclasses usam as rotas, os parâmetros e as traduções de ElementoRede
  def self.model_name
    self == ElementoRede ? super : ElementoRede.model_name
  end

  def to_s
    nome
  end

  # Espaços colados junto com o endereço não o tornam inválido
  def ip=(endereco)
    super(endereco.is_a?(String) ? endereco.strip : endereco)
  end

  def ipv6=(endereco)
    super(endereco.is_a?(String) ? endereco.strip : endereco)
  end

  def device_id
    device_escolhido? ? @device_escolhido : device&.id
  end

  # Só guarda a escolha: o vínculo é gravado depois de o nó ser salvo, para um
  # formulário inválido não gravar nada. Aceita o id de um device livre,
  # NOVO_DEVICE ou em branco, que desvincula o atual.
  def device_id=(id)
    @device_escolhido = id.to_s
  end

  # O device que o nó tinha quando o formulário foi aberto. Se outra pessoa o
  # trocou desde então, a escolha feita na página antiga não desfaz a troca.
  def device_id_original=(id)
    @device_id_original = id.to_s
  end

  private

  def device_escolhido?
    !@device_escolhido.nil?
  end

  # Um endereço inválido vira nil na conversão e seria perdido em silêncio; um
  # com máscara perderia os bits do host
  def validar_enderecos
    { ip: [:ipv4?, 32], ipv6: [:ipv6?, 128] }.each do |campo, (familia, prefixo)|
      next if read_attribute_before_type_cast(campo).blank?

      endereco = public_send(campo)
      errors.add(campo, :invalid) unless endereco&.public_send(familia) && endereco.prefix == prefixo
    end
  end

  def validar_device_escolhido
    return errors.add(:base, :excluido) unless bloquear_registro

    atual = device_atual
    # O formulário mostrado de novo parte do device atual, não do que estava em memória
    association(:device).target = atual
    return if @device_escolhido == atual&.id.to_s
    return validar_formulario_antigo if formulario_antigo?(atual)

    validar_dados_do_device(atual) if atual
    validar_novo_dono
  end

  def formulario_antigo?(atual)
    !@device_id_original.nil? && @device_id_original != atual&.id.to_s
  end

  # Quem não mexeu no device mantém o atual; quem mexeu precisa confirmar
  def validar_formulario_antigo
    if @device_escolhido == @device_id_original
      @device_escolhido = nil
    else
      errors.add(:device_id, :alterado)
    end
  end

  def validar_novo_dono
    case @device_escolhido
    when '' then nil
    when NOVO_DEVICE then validar_device_novo
    else
      # O lock impede que outro cadastro vincule o device antes do after_save
      device = Device.lock.find_by(id: @device_escolhido)
      return errors.add(:device_id, :indisponivel) unless device && device.deviceable_id.nil?

      validar_dados_do_device(device)
    end
  end

  # Um device antigo inválido (MAC repetido) faria o after_save falhar sem mensagem
  def validar_dados_do_device(device)
    return if device.valid?

    errors.add(:device_id, :dados_invalidos, device: device.label_for_select,
                                             motivo: device.errors.full_messages.to_sentence)
  end

  def validar_device_novo
    device = montar_device_novo
    errors.add(:novo_device_equipamento_id, :blank) if device.equipamento.nil?
    device.validate
    device.errors[:mac].each { |mensagem| errors.add(:novo_device_mac, mensagem) }
  end

  # Serializa as alterações de device do mesmo nó. Devolve nil se ele foi excluído.
  def bloquear_registro
    new_record? || ElementoRede.lock.where(id: id).pick(:id)
  end

  # Consulta o banco: depois do lock, o que está em memória ou no cache pode estar velho
  def device_atual
    Device.uncached { Device.find_by(deviceable: self) } if persisted?
  end

  def montar_device_novo
    Devices::Generico.new(equipamento: Equipamento.find_by(id: novo_device_equipamento_id), mac: novo_device_mac)
  end

  def aplicar_device_escolhido
    escolhido = @device_escolhido == NOVO_DEVICE ? montar_device_novo : Device.find_by(id: @device_escolhido)
    @device_escolhido = nil
    atual = device_atual

    if atual != escolhido
      # Primeiro libera o antigo: cada nó tem no máximo um device
      atual&.update!(deviceable: nil)
      escolhido&.update!(deviceable: self)
    end
    reload_device
  end
end
