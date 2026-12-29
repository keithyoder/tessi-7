# frozen_string_literal: true

module Devices
  # Equipamento ao qual o ERP nunca se conecta (switches, OLTs). Só registra o
  # modelo e o MAC: não lê, não configura e não tem credenciais padrão.
  class Generico < Device
    private

    def default_user = nil
  end
end
