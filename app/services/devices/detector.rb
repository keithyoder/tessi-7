# frozen_string_literal: true

module Devices
  # Identifica, via SNMP, qual classe de Device corresponde a um IP —
  # usado por Devices::Provisioner antes de criar o registro. Atenção:
  # Enlace::ProvisionarDispositivosService não passa por aqui; cria
  # Devices::Ubiquiti diretamente.
  class Detector
    require 'snmp'

    SYS_DESCR_OID = '1.3.6.1.2.1.1.1.0'
    SYS_OBJECT_ID_OID = '1.3.6.1.2.1.1.2.0'
    AIRFIBER_MODELO_OID = 'SNMPv2-SMI::enterprises.41112.1.10.1.3.2.0'
    AIRFIBER_LEGADO_FIRMWARE_OID = 'SNMPv2-SMI::enterprises.41112.1.3.2.1.40.1'
    COMMUNITY = Devices::Ubiquiti::Provisioner::SNMP_COMMUNITY

    # Ramos da MIB da Ubiquiti (enterprise 41112) próprios dos rádios: airMAX
    # e airFiber 60. O 41112 sozinho não basta: EdgeRouter e OLT usam o .1.5
    # e os APs UniFi, o .1.6.
    AIRMAX_OID = '1.3.6.1.4.1.41112.1.4'
    AIRFIBER60_OID = '1.3.6.1.4.1.41112.1.11'

    # dot11ResourceInfoTable: fabricante e modelo da interface sem fio. Cobre
    # os firmwares que não publicam o ramo airMAX. Aceita qualquer equipamento
    # sem fio que se declare Ubiquiti, inclusive um AP UniFi que publique esta
    # tabela.
    DOT11_FABRICANTE_E_MODELO_OID = '1.2.840.10036.3.1.2.1'
    FABRICANTE_UBIQUITI = /ubiquiti/i

    def self.resolve(ip)
      new(ip).resolve
    end

    def initialize(ip)
      @ip = ip
    end

    def resolve
      return Devices::AirFiber if airfiber?
      return Devices::AirFiberLegado if airfiber_legado?

      descr = sys_descr
      return nil if descr.nil?
      return Devices::Mikrotik if descr.match?(/\ARouterOS/i)
      return Devices::Ubiquiti if radio_ubiquiti?

      Rails.logger.warn("[Detector] equipamento não reconhecido em #{ip}: #{descr.inspect}")
      nil
    end

    private

    attr_reader :ip

    # AirFiber mais novo (ex.: 5XHD) expõe a própria OID de modelo no
    # branch dedicado — só um AirFiber real responde algo válido ali.
    def airfiber?
      probe(AIRFIBER_MODELO_OID)
    end

    # Gerações mais antigas (ex.: AF-5X, firmware 4.1.0) não têm o branch
    # acima nem mencionam "airfiber" no sysDescr — só um sysDescr
    # genérico de kernel, indistinguível por texto de um airMAX antigo.
    # Ainda assim respondem no branch legado (.3.*), então testamos
    # diretamente a OID de firmware desse branch.
    def airfiber_legado?
      probe(AIRFIBER_LEGADO_FIRMWARE_OID)
    end

    # O sysDescr de um rádio airMAX é só a versão do kernel ("Linux 2.6.32..."),
    # igual à de qualquer outro equipamento com Linux. Por isso a identificação
    # exige um sinal positivo, nunca é por eliminação.
    def radio_ubiquiti?
      algum_valor?(AIRMAX_OID) || algum_valor?(AIRFIBER60_OID) || sys_object_id_airmax? ||
        algum_valor?(DOT11_FABRICANTE_E_MODELO_OID) { |valor| fabricante_ou_modelo_ubiquiti?(valor) }
    end

    # Só vale o sysObjectID dentro do ramo airMAX. O outro valor comum nos
    # rádios, 1.3.6.1.4.1.10002.1, também aparece em switches da Ubiquiti.
    # Compara a OID numérica: o to_s devolve o nome simbólico da MIB.
    def sys_object_id_airmax?
      with_snmp_manager do |manager|
        valor = manager.get([SYS_OBJECT_ID_OID]).varbind_list.first.value
        valor.is_a?(SNMP::ObjectId) && valor.subtree_of?(AIRMAX_OID)
      end
    rescue SNMP::RequestTimeout, Errno::EHOSTUNREACH
      false
    end

    def fabricante_ou_modelo_ubiquiti?(valor)
      valor.match?(FABRICANTE_UBIQUITI) ||
        ::Ubiquiti::ModelNormalizer::PATTERNS.any? { |padrao| valor.match?(padrao[:match]) }
    end

    # Percorre o ramo porque o índice das tabelas varia entre modelos. Sem
    # bloco, basta existir um valor não vazio no ramo.
    def algum_valor?(ramo)
      with_snmp_manager do |manager|
        manager.walk(ramo) do |vb|
          valor = vb.value.to_s
          return true if valid_snmp_value?(valor) && (!block_given? || yield(valor))
        end
      end
      false
    rescue SNMP::RequestTimeout, Errno::EHOSTUNREACH
      false
    end

    def probe(oid)
      with_snmp_manager do |manager|
        response = manager.get([oid])
        valid_snmp_value?(response.varbind_list.first.value.to_s)
      end
    rescue SNMP::RequestTimeout, Errno::EHOSTUNREACH
      false
    end

    def sys_descr
      with_snmp_manager do |manager|
        manager.get([SYS_DESCR_OID]).varbind_list.first.value.to_s
      end
    rescue SNMP::RequestTimeout, Errno::EHOSTUNREACH
      nil
    end

    def with_snmp_manager(&)
      SNMP::Manager.open(host: ip.to_s, community: COMMUNITY, port: 161,
                         version: :SNMPv1, timeout: 2, retries: 1, &)
    end

    def valid_snmp_value?(value)
      value.present? && %w[Null noSuchInstance noSuchObject].exclude?(value)
    end
  end
end
