# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Excecao do
  before { sem_roteador! }

  def excecao(contrato, tipo, valido_ate)
    contrato.excecoes.create!(tipo: tipo, valido_ate: valido_ate, usuario: 'spec')
  end

  describe 'tipo da exceção' do
    let(:contrato) { contrato_sem_faturas }

    it 'não trata um desbloqueio como bloqueio' do
      excecao(contrato, :Desbloqueio, Date.current)

      expect(contrato.excecoes.validas_para_bloqueio).to be_empty
      expect(contrato.excecoes.validas_para_desbloqueio.count).to eq(1)
    end

    it 'não trata um bloqueio como desbloqueio' do
      excecao(contrato, :Bloqueio, Date.current)

      expect(contrato.excecoes.validas_para_desbloqueio).to be_empty
      expect(contrato.excecoes.validas_para_bloqueio.count).to eq(1)
    end

    it 'mantém o bloqueio manual quando também há um desbloqueio' do
      excecao(contrato, :Desbloqueio, Date.current)
      excecao(contrato, :Bloqueio, Date.current)

      expect(contrato.suspender?).to be(true)
    end
  end

  Spec::BloqueioHelpers::FUSOS_DO_SERVIDOR.each do |fuso|
    context "com o servidor em #{fuso}" do
      around { |exemplo| com_fuso_do_servidor(fuso) { exemplo.run } }

      %w[20:59 21:30 23:59 00:05].each do |hora|
        context "para uma exceção criada às #{hora}" do
          let(:contrato) do
            viajar_para('2026-03-02 12:00')
            contrato_sem_faturas.tap { |c| fatura_para(c, vencimento: Date.new(2026, 2, 1)) }
          end
          let!(:conexao) { conexao_para(contrato, bloqueado: true) }

          def situacao_em(horario)
            viajar_para(horario)
            Contrato.find(contrato.id).atualizar_conexoes
            conexao.reload.bloqueado
          end

          it 'libera na hora, até o fim de valido_ate, e depois bloqueia de novo' do
            viajar_para("2026-03-10 #{hora}")
            excecao(contrato, :Desbloqueio, Date.new(2026, 3, 11))

            expect(situacao_em("2026-03-10 #{hora}")).to be(false)
            no_dia_seguinte = %w[00:05 20:59 21:30 23:59].map { |h| situacao_em("2026-03-11 #{h}") }
            expect(no_dia_seguinte).to all(be(false))
            expect(situacao_em('2026-03-12 00:05')).to be(true)
          end

          it 'aplica o bloqueio manual na hora e até o fim de valido_ate' do
            viajar_para("2026-03-10 #{hora}")
            excecao(contrato, :Bloqueio, Date.new(2026, 3, 11))

            expect(contrato.excecoes.validas_para_bloqueio).to be_present
            viajar_para('2026-03-11 23:59')
            expect(contrato.excecoes.validas_para_bloqueio).to be_present
            viajar_para('2026-03-12 00:05')
            expect(contrato.excecoes.validas_para_bloqueio).to be_empty
          end
        end
      end
    end
  end
end
