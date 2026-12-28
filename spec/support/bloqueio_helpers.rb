# frozen_string_literal: true

module Spec
  module BloqueioHelpers
    FUSOS_DO_SERVIDOR = %w[UTC America/Sao_Paulo].freeze

    # Executa o bloco como se o relógio do servidor estivesse no fuso dado
    def com_fuso_do_servidor(fuso)
      anterior = ENV.fetch('TZ', nil)
      ENV['TZ'] = fuso
      yield
    ensure
      travel_back
      ENV['TZ'] = anterior
    end

    # Congela o relógio no horário de Brasília, por exemplo '2026-03-10 21:30'
    def viajar_para(horario)
      travel_to Time.zone.parse(horario)
    end

    def sem_roteador!
      # rubocop:disable RSpec/AnyInstance
      allow_any_instance_of(Conexao).to receive(:desconectar)
      allow_any_instance_of(Conexao).to receive(:criar_atendimento)
      # rubocop:enable RSpec/AnyInstance
    end

    def contrato_sem_faturas(perfil: create(:pagamento_perfil))
      contrato = create(:contrato, pagamento_perfil: perfil, parcelas_instalacao: 0)
      Fatura.where(contrato_id: contrato.id).delete_all
      contrato.reload
    end

    def conexao_para(contrato, **atributos)
      create(:conexao, contrato: contrato, pessoa: contrato.pessoa, **atributos)
    end

    def fatura_para(contrato, vencimento:, **atributos)
      create(:fatura, contrato: contrato, vencimento: vencimento, **atributos)
    end
  end
end

RSpec.configure do |config|
  config.include Spec::BloqueioHelpers
end
