# frozen_string_literal: true

require 'rails_helper'

# Pedidos ao mesmo tempo precisam de conexões separadas, que só enxergam dados gravados
RSpec.describe Sac::LiberarService do
  self.use_transactional_tests = false

  around do |exemplo|
    banco = ActiveRecord::Base.connection
    tabelas_da_aplicacao = banco.tables - %w[schema_migrations ar_internal_metadata]
    vazias = tabelas_da_aplicacao.reject do |tabela|
      banco.select_value("SELECT 1 FROM #{banco.quote_table_name(tabela)} LIMIT 1")
    end
    exemplo.run
  ensure
    # Apaga somente o que este exemplo criou
    tabelas = vazias.map { |tabela| banco.quote_table_name(tabela) }
    banco.execute("TRUNCATE #{tabelas.join(', ')} CASCADE")
  end

  before { sem_roteador! }

  let!(:conexao) do
    contrato = contrato_sem_faturas
    fatura_para(contrato, vencimento: Date.current - 30)
    conexao_para(contrato, bloqueado: true)
  end

  def pedidos_simultaneos
    largada = Queue.new
    pedidos = Array.new(2) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          largada.pop
          described_class.call(Conexao.find(conexao.id))
        end
      end
    end
    2.times { largada << true }
    pedidos.map(&:value)
  end

  # Segura cada pedido logo depois de conferir a permissão, para que os dois se cruzem
  def atrasar_a_gravacao
    allow_any_instance_of(Sac::Situacao).to receive(:pode_liberar?).and_wrap_original do |original| # rubocop:disable RSpec/AnyInstance
      original.call.tap { sleep 0.3 }
    end
  end

  it 'libera uma única vez' do
    atrasar_a_gravacao

    expect(pedidos_simultaneos).to contain_exactly(true, false)
    expect(Excecao.count).to eq(1)
  end

  it 'libera uma única vez pelo índice único, mesmo sem a fila no contrato' do
    atrasar_a_gravacao
    allow(Contrato).to receive(:lock).and_return(Contrato)

    expect(pedidos_simultaneos).to contain_exactly(true, false)
    expect(Excecao.count).to eq(1)
  end
end
