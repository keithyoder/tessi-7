# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SuspensaoAgendadaJob do
  before { sem_roteador! }

  # Perfil do tipo boleto para que criar a fatura não gere cobrança na Efí
  let(:perfil_efi) { create(:pagamento_perfil, banco: 364) }
  let(:recebimentos) { contrato_sem_faturas(perfil: perfil_efi) }
  # 2026-03-11 é uma quarta-feira
  let(:hoje) { Date.new(2026, 3, 11) }
  # Cliente vencido há 20 dias e ainda conectado: é quem a execução deve bloquear
  let(:devedor) { contrato_sem_faturas.tap { |c| fatura_para(c, vencimento: hoje - 20) } }
  let!(:conexao) { conexao_para(devedor, bloqueado: false) }

  # Faturas pagas cujo retorno chegou no dia, no horário dado
  def lote(quantidade, dia:, hora: '07:05', pago_em: dia - 1, perfil: perfil_efi)
    retorno = create(:retorno, pagamento_perfil: perfil, data: dia,
                               created_at: Time.zone.parse("#{dia} #{hora}"))
    quantidade.times do
      fatura_para(recebimentos, vencimento: dia - 1, pagamento_perfil: perfil)
        .update_columns(liquidacao: pago_em, retorno_id: retorno.id) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def executar(horario = "#{hoje} 09:00")
    viajar_para(horario)
    described_class.perform_now
    conexao.reload.bloqueado
  end

  Spec::BloqueioHelpers::FUSOS_DO_SERVIDOR.each do |fuso|
    context "com o servidor em #{fuso}" do
      around { |exemplo| com_fuso_do_servidor(fuso) { exemplo.run } }

      context 'com o mínimo de ontem' do
        before { lote(3, dia: hoje - 1) }

        { 9 => false, 10 => true, 11 => true }.each do |quantidade, bloqueia|
          it "com #{quantidade} pagamentos hoje #{bloqueia ? 'suspende' : 'não altera nada'}" do
            lote(quantidade, dia: hoje)

            expect(executar).to be(bloqueia)
          end
        end

        it 'não conta Pix pago no próprio dia' do
          lote(9, dia: hoje)
          lote(5, dia: hoje, pago_em: hoje)

          expect(executar).to be(false)
        end

        it 'não conta retorno criado a partir das 9h' do
          lote(9, dia: hoje)
          lote(5, dia: hoje, hora: '09:00')

          expect(executar("#{hoje} 16:30")).to be(false)
        end

        it 'não conta faturas de outros bancos' do
          lote(9, dia: hoje)
          lote(5, dia: hoje, perfil: create(:pagamento_perfil, banco: 33))

          expect(executar).to be(false)
        end

        %w[00:05 07:30 08:59].each do |hora|
          it "não executa às #{hora}, antes da hora de corte" do
            lote(10, dia: hoje, hora: '00:01')

            expect(executar("#{hoje} #{hora}")).to be(false)
          end
        end

        %w[20:59 21:30 23:59].each do |hora|
          it "conta o mesmo lote se executar atrasado, às #{hora}" do
            lote(10, dia: hoje)

            expect(executar("#{hoje} #{hora}")).to be(true)
          end

          it "não usa o lote do dia seguinte às #{hora}" do
            lote(10, dia: hoje + 1)

            expect(executar("#{hoje} #{hora}")).to be(false)
          end
        end
      end

      it 'não altera nada com 2 pagamentos ontem' do
        lote(10, dia: hoje)
        lote(2, dia: hoje - 1)

        expect(executar).to be(false)
      end
    end
  end

  describe 'calendário' do
    # Lotes chegam só em dias úteis. 2026-03-18 (quarta) é tratado como feriado.
    before do
      [9, 10, 11, 12, 13, 16, 17, 19, 20].each { |dia| lote(10, dia: Date.new(2026, 3, dia)) }
    end

    def executa?(dia)
      viajar_para("2026-03-#{dia} 09:00")
      Faturas::ConfirmacaoBancaria.new.confirmada?
    end

    it 'numa semana normal executa de terça a sexta' do
      expect((9..15).select { |dia| executa?(format('%02d', dia)) }).to eq([10, 11, 12, 13])
    end

    it 'não executa no feriado nem no dia seguinte' do
      expect((16..20).select { |dia| executa?(dia) }).to eq([17, 20])
    end
  end

  describe 'mínimos configuráveis' do
    before do
      lote(4, dia: hoje)
      lote(1, dia: hoje - 1)
    end

    it 'usa os valores gravados nas configurações' do
      Setting.suspensao_minimo_hoje = 4
      Setting.suspensao_minimo_ontem = 1

      expect(executar).to be(true)
    end

    ['', '0', '-1'].each do |valor|
      it "usa o padrão quando o valor gravado é #{valor.inspect}" do
        Setting.suspensao_minimo_hoje = valor
        Setting.suspensao_minimo_ontem = valor

        expect(executar).to be(false)
      end
    end
  end

  describe 'agendamento' do
    let(:agenda) { YAML.load_file(Rails.root.join('config/schedule.yml')) }

    it 'roda todo dia às 9h de Brasília, sempre com a trava' do
      entrada = agenda.values.find { |job| job['class'] == described_class.name }
      proxima = Fugit.parse_cron(entrada['cron']).next_time(Time.utc(2026, 3, 14, 13))

      expect(proxima.to_t.utc).to eq(Time.utc(2026, 3, 15, 12))
      expect(agenda.values.pluck('class')).not_to include('SuspensaoAutomaticaJob')
    end
  end
end
