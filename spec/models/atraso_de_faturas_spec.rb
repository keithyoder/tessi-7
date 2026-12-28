# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Atraso das faturas na virada do dia' do # rubocop:disable RSpec/DescribeClass
  before { sem_roteador! }

  Spec::BloqueioHelpers::FUSOS_DO_SERVIDOR.each do |fuso|
    context "com o servidor em #{fuso}" do
      around { |exemplo| com_fuso_do_servidor(fuso) { exemplo.run } }

      let(:vencimento) { Date.new(2026, 3, 1) }
      let(:contrato) do
        viajar_para('2026-03-02 12:00')
        contrato_sem_faturas
      end
      let!(:fatura) { fatura_para(contrato, vencimento: vencimento) }

      def em_atraso?(horario, dias)
        viajar_para(horario)
        Contrato.find(contrato.id).faturas_em_atraso(dias).positive?
      end

      [5, 15].each do |dias|
        it "passa a contar atraso de #{dias} dias somente à meia-noite de Brasília" do
          vespera = vencimento + dias - 1
          dia = vencimento + dias

          expect(%w[09:00 20:59 21:30 23:59].map { |h| em_atraso?("#{vespera} #{h}", dias) }).to all(be(false))
          expect(%w[00:05 09:00 20:59 21:30 23:59].map { |h| em_atraso?("#{dia} #{h}", dias) }).to all(be(true))
        end
      end

      # Os escopos exigem um dia a mais do que Contrato#faturas_em_atraso, como já faziam durante o dia
      { inadimplentes: 5, suspensos: 15, vencidas: 1 }.each do |escopo, dias|
        it "inclui a fatura em Fatura.#{escopo} somente à meia-noite de Brasília" do
          viajar_para("#{vencimento + dias} 23:59")
          expect(Fatura.public_send(escopo)).not_to include(fatura)

          viajar_para("#{vencimento + dias + 1} 00:05")
          expect(Fatura.public_send(escopo)).to include(fatura)
        end
      end

      it 'inclui o contrato em Contrato.suspendiveis somente à meia-noite de Brasília' do
        conexao_para(contrato, bloqueado: false)

        viajar_para("#{vencimento + 15} 23:59")
        expect(Contrato.suspendiveis).not_to include(contrato)

        viajar_para("#{vencimento + 16} 00:05")
        expect(Contrato.suspendiveis).to include(contrato)
      end

      it 'retira o contrato de Contrato.liberaveis somente à meia-noite de Brasília' do
        conexao_para(contrato, bloqueado: true)

        viajar_para("#{vencimento + 15} 23:59")
        expect(Contrato.liberaveis.to_a).to include(contrato)

        viajar_para("#{vencimento + 16} 00:05")
        expect(Contrato.liberaveis.to_a).not_to include(contrato)
      end
    end
  end
end
