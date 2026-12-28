# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SuspensaoAutomaticaJob do
  before { sem_roteador! }

  def devedor
    contrato_sem_faturas.tap { |c| fatura_para(c, vencimento: Date.current - 20) }
  end

  it 'executa sem conferir os pagamentos, para uso no console' do
    conexao = conexao_para(devedor, bloqueado: false)

    described_class.perform_now

    expect(conexao.reload.bloqueado).to be(true)
  end

  it 'para na virada do dia' do
    viajar_para('2026-03-13 23:59')
    primeiro = conexao_para(devedor, bloqueado: false)
    segundo = conexao_para(devedor, bloqueado: false)
    # A primeira desconexão demora até depois da meia-noite
    allow_any_instance_of(Conexao).to receive(:desconectar) do # rubocop:disable RSpec/AnyInstance
      viajar_para('2026-03-14 00:01')
    end

    described_class.perform_now

    expect(primeiro.reload.bloqueado).to be(true)
    expect(segundo.reload.bloqueado).to be(false)
  end

  it 'não bloqueia quem paga enquanto a execução está em andamento' do
    primeiro = conexao_para(devedor, bloqueado: false)
    contrato = devedor
    segundo = conexao_para(contrato, bloqueado: false)
    # O pagamento do segundo contrato chega enquanto o primeiro é desconectado
    allow_any_instance_of(Conexao).to receive(:desconectar) do # rubocop:disable RSpec/AnyInstance
      contrato.faturas.update_all(liquidacao: Date.current) # rubocop:disable Rails/SkipsModelValidations
    end

    described_class.perform_now

    expect(primeiro.reload.bloqueado).to be(true)
    expect(segundo.reload.bloqueado).to be(false)
  end
end
