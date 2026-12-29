# frozen_string_literal: true

module Devices
  # Equipamento ao qual o ERP nunca se conecta (switches, OLTs). Só registra o
  # modelo e o MAC: não lê, não configura e não tem credenciais padrão.
  class Generico < Device
    FORMATO_MAC = /\A\h{2}(:\h{2}){5}\z/

    # O MAC é digitado: grava no mesmo formato dos leitores SNMP (AA:BB:CC:DD:EE:FF)
    normalizes :mac, with: lambda { |mac|
      digitos = mac.gsub(/[\s:.-]/, '')
      digitos.match?(/\A\h{12}\z/) ? digitos.upcase.scan(/../).join(':') : mac
    }

    validates :mac, format: { with: FORMATO_MAC }, allow_nil: true

    private

    def default_user = nil
  end
end
