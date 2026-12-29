# frozen_string_literal: true

# Verifica, via SNMP, os IPs configurados nas duas pontas de um enlace de
# rádio e cria os devices correspondentes quando ainda não existirem, com a
# classe identificada pelo Devices::Detector.
#
# Uso:
#   resultado = Enlace::ProvisionarDispositivosService.new(enlace: enlace).call
#
#   resultado.criados    # => [<EnlaceExtremidade posicao: A>]
#   resultado.ignorados  # => { <extremidade B> => :sem_ip }
#
class Enlace::ProvisionarDispositivosService # rubocop:disable Style/ClassAndModuleChildren
  Resultado = Struct.new(:criados, :ignorados, keyword_init: true) do
    def algum_criado?
      criados.any?
    end
  end

  def initialize(enlace:)
    @enlace = enlace
  end

  def call
    raise ArgumentError, 'enlace precisa ser do tipo Radio' unless enlace.tecnologia_Radio?

    criados = []
    ignorados = {}

    enlace.extremidades.each do |extremidade|
      motivo = provisionar(extremidade)
      motivo == :criado ? criados << extremidade : ignorados[extremidade] = motivo
    end

    Resultado.new(criados: criados, ignorados: ignorados)
  end

  private

  attr_reader :enlace

  def provisionar(extremidade)
    return :sem_ip if extremidade.ip.blank?

    criacao = extremidade.device.nil?
    device = extremidade.device || novo_device(extremidade)
    return :nao_reconhecido if device.nil?
    return :nao_suportado unless device.respond_to?(:atualizar_snmp!)

    return :inacessivel unless device.atualizar_snmp!

    criacao ? :criado : :atualizado
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn("[Enlace ##{enlace.id}] falha ao criar/atualizar device para extremidade ##{extremidade.id}: #{e.message}")
    :mac_duplicado
  end

  def novo_device(extremidade)
    Devices::Detector.resolve(extremidade.ip.to_s)&.new(deviceable: extremidade)
  end
end
