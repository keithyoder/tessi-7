# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'SAC', type: :request do
  let(:pessoa) { create(:pessoa, :fisica, nome: 'Fulana Sobrenome') }
  let(:vencimento) { 20.days.ago.to_date }
  let(:contrato) { any_contrato(pessoa: pessoa) }
  let!(:conexao) do
    create(:conexao, pessoa: pessoa, contrato: contrato, ip: '192.0.2.10', ipv6: '2001:db8:0:100::/56')
  end

  before { create(:fatura, contrato: contrato, vencimento: vencimento) }

  # A saudação muda entre as duas páginas
  def saudacao(pagina)
    pagina.end_with?('inadimplencia') ? 'Olá Fulana,' : 'Olá, Fulana.'
  end

  def acessar(pagina, origem, headers: {})
    get pagina, headers: headers, env: { 'REMOTE_ADDR' => origem }
  end

  it 'trata o espaço não separável como separador do nome' do
    pessoa.update!(nome: "Fulana\u00a0Sobrenome")

    acessar('/sac/suspensao', '192.0.2.10')

    expect(response.body).to include('Olá, Fulana.')
    expect(response.body).not_to include('Sobrenome')
  end

  it 'não mostra a data de um contrato que está no nome de outra pessoa' do
    contrato.update!(pessoa: create(:pessoa, :fisica))

    acessar('/sac/suspensao', '192.0.2.10')

    expect(response.body).not_to include(I18n.l(vencimento))
  end

  %w[/sac /sac/suspensao /sac/inadimplencia].each do |pagina|
    describe "GET #{pagina}" do
      it 'mostra somente o primeiro nome ao cliente identificado por IPv4' do
        acessar(pagina, '192.0.2.10')

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(saudacao(pagina))
        expect(response.body).not_to include('Sobrenome')
      end

      it 'identifica o cliente pelo prefixo IPv6' do
        acessar(pagina, '2001:db8:0:1aa::1')

        expect(response.body).to include(saudacao(pagina))
      end

      it 'mostra a página genérica quando não identifica a conexão' do
        acessar(pagina, '198.51.100.1')

        expect(response.body).to include('Não conseguimos identificar sua conexão')
        expect(response.body).not_to include('Fulana', I18n.l(vencimento))
      end

      it 'mostra a página genérica quando há mais de uma conexão' do
        create(:conexao, ip: '192.0.2.10', ponto: conexao.ponto)

        acessar(pagina, '192.0.2.10')

        expect(response.body).to include('Não conseguimos identificar sua conexão')
        expect(response.body).not_to include('Fulana')
      end

      %w[X-Forwarded-For Client-Ip X-Real-Ip Forwarded Remote-Addr].each do |cabecalho|
        it "considera apenas o endereço de origem, não o cabeçalho #{cabecalho}" do
          valor = cabecalho == 'Forwarded' ? 'for=192.0.2.10' : '192.0.2.10'

          acessar(pagina, '198.51.100.1', headers: { cabecalho => valor })

          expect(response.body).not_to include('Fulana')
        end
      end

      it 'não permite armazenar nem indexar a página' do
        acessar(pagina, '192.0.2.10')

        expect(response.headers['Cache-Control']).to eq('no-store')
        expect(response.headers['X-Robots-Tag']).to include('noindex')
      end
    end
  end
end
