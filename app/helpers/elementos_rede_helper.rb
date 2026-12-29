# frozen_string_literal: true

module ElementosRedeHelper
  NOMES_DOS_TIPOS = { 'Switch' => 'Switch', 'Olt' => 'OLT', 'Roteador' => 'Roteador', 'Radio' => 'Rádio' }.freeze
  ICONES_DOS_TIPOS = {
    'Switch' => 'bi-ethernet', 'Olt' => 'bi-diagram-3', 'Roteador' => 'bi-router', 'Radio' => 'bi-broadcast'
  }.freeze

  def tipos_de_elemento_rede
    ElementoRede::TIPOS.map { |tipo| [NOMES_DOS_TIPOS.fetch(tipo), tipo] }
  end

  def badge_do_tipo(elemento)
    tag.span(class: 'badge bg-light text-dark') do
      safe_join([tag.i(class: "bi #{ICONES_DOS_TIPOS.fetch(elemento.type)} me-1"),
                 NOMES_DOS_TIPOS.fetch(elemento.type)])
    end
  end

  def badge_de_situacao(elemento)
    elemento.ativo? ? tag.span('Ativo', class: 'badge bg-success') : tag.span('Inativo', class: 'badge bg-secondary')
  end

  # Nenhum, cadastrar um novo, o device atual e os que não têm dono
  def opcoes_de_device(elemento)
    atual = Device.where(deviceable: elemento) if elemento.persisted?
    livres = Device.unlinked
    devices = (atual ? livres.or(atual) : livres).includes(:equipamento).order(:mac, :id)

    opcoes = devices.map do |device|
      [device.deviceable_id ? "#{device.label_for_select} (atual)" : device.label_for_select, device.id]
    end
    [['Cadastrar novo dispositivo…', ElementoRede::NOVO_DEVICE], *opcoes]
  end

  def opcoes_de_equipamento
    Equipamento.order(:fabricante, :modelo).map do |equipamento|
      [[equipamento.descricao.strip, equipamento.tipo&.tr('_', ' ')].compact_blank.join(' · '), equipamento.id]
    end
  end
end
