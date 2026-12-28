# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'SAC: pagar pela página', type: :request do
  let(:banco) { 1 }
  let(:contrato) { contrato_sem_faturas(perfil: create(:pagamento_perfil, banco: banco)) }
  let(:pix) { '00020101021226EXEMPLO-CODIGO-PIX-DE-TESTE6304ABCD' }
  let(:linha_efi) { '36490.00050 12345.678901 23456.789012 1 00000000010000' }

  before do
    sem_roteador!
    viajar_para('2026-03-10 12:00')
    conexao_para(contrato, ip: '192.0.2.10', bloqueado: true)
  end

  def fatura(**atributos)
    fatura_para(contrato, vencimento: Date.new(2026, 2, 10), **atributos)
  end

  def pagina
    get '/sac', env: { 'REMOTE_ADDR' => '192.0.2.10' }
    response.parsed_body
  end

  def codigos_para_copiar
    pagina.css('button[data-copiar]').pluck('data-copiar')
  end

  context 'com um boleto da Efí' do
    let(:banco) { 364 }

    it 'mostra o QR code e o Pix, e a linha emitida pela Efí' do
      fatura(pix: pix, codigo_de_barras: linha_efi)

      html = pagina

      expect(html.at_css('svg.qr path')).to be_present
      expect(html.css('.codigo').map(&:text)).to eq([pix, linha_efi])
      expect(codigos_para_copiar).to eq([pix, linha_efi.gsub(/\D/, '')])
    end

    it 'não recalcula a linha quando não há a emitida' do
      fatura(pix: pix)

      expect(codigos_para_copiar).to eq([pix])
      expect(response.body).not_to include('Ou pague o boleto')
    end
  end

  [[1, '18', 1_234_567], [33, '101', 1_234_567], [104, '1', 123_456]].each do |codigo, carteira, cedente|
    context "com um boleto do banco #{codigo}" do
      let(:contrato) do
        contrato_sem_faturas(perfil: create(:pagamento_perfil, banco: codigo, carteira: carteira, cedente: cedente))
      end

      it 'mostra a mesma linha do boleto impresso' do
        impressa = Fatura.find(fatura.id).boleto.codigo_barras.linha_digitavel

        expect(codigos_para_copiar).to eq([impressa.gsub(/\D/, '')])
      end
    end
  end

  it 'mostra somente a linha digitável quando não há Pix' do
    fatura

    expect(codigos_para_copiar.sole.length).to eq(47)
    expect(response.body).to include('Fatura de fevereiro', 'Venceu em 10/02/2026', 'R$ 100,00', 'Pague o boleto')
    expect(response.body).not_to include('Pague com Pix')
  end

  context 'sem Pix nem boleto' do
    let(:banco) { 364 }

    it 'mostra valor, vencimento, o telefone e ainda oferece a liberação' do
      fatura

      html = pagina

      expect(codigos_para_copiar).to be_empty
      expect(response.body).to include('R$ 100,00', 'Venceu em 10/02/2026', 'Código de pagamento indisponível',
                                       'pagamento da fatura de fevereiro', 'Liberar para pagar')
      expect(html.at_css('a.botao[href^="tel:"]').text).to include('Ligar para')
    end
  end

  it 'põe a liberação, no celular, entre o primeiro cartão e os demais' do
    fatura(pix: pix)

    expect(pagina.css('.coluna-faturas > section').pluck('class')).to eq(['cartao primeiro com-pix', 'cartao demais'])
  end

  it 'embute tudo na página, sem arquivos de fora' do
    fatura(pix: pix)

    html = pagina

    fontes = html.css('[src]').pluck('src') + html.css('link[href]').pluck('href')
    expect(fontes).to all(start_with('data:'))
    expect(response.body).not_to match(/url\(|@import/)
  end

  it 'não mostra faturas pagas, canceladas ou a vencer' do
    fatura(liquidacao: Date.current, valor: 11)
    fatura(cancelamento: Time.current, valor: 22)
    fatura_para(contrato, vencimento: Date.current, valor: 33)

    expect(pagina.css('.resumo')).to be_empty
  end
end
