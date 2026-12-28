# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'SAC: liberar para pagar', type: :request do
  let(:botao) { 'Liberar para pagar' }
  let(:origem_do_cliente) { '192.0.2.10' }
  let(:contrato) { contrato_sem_faturas }
  let!(:conexao) { conexao_para(contrato, ip: origem_do_cliente, bloqueado: true) }
  let!(:fatura) { fatura_para(contrato, vencimento: Date.new(2026, 2, 10)) }

  before do
    sem_roteador!
    viajar_para('2026-03-10 21:30')
  end

  def acessar(caminho = '/sac', origem: origem_do_cliente)
    get caminho, env: { 'REMOTE_ADDR' => origem }
    response.body
  end

  def liberar(origem: origem_do_cliente, params: {}, headers: {})
    post '/sac/liberar', params: params, headers: headers, env: { 'REMOTE_ADDR' => origem }
  end

  it 'oferece a liberação e pede confirmação' do
    expect(acessar).to include(botao)
    expect(response.body).not_to include('Sim, liberar agora')

    expect(acessar('/sac?confirmar=1')).to include('Sim, liberar agora', '11/03 às 23:59', 'action="/sac/liberar"')
  end

  it 'nunca libera por GET' do
    acessar('/sac?confirmar=1')
    acessar('/sac/liberar')

    expect(response).to have_http_status(:not_found)
    expect(Excecao.count).to eq(0)
    expect(conexao.reload.bloqueado).to be(true)
  end

  it 'libera até o fim do dia seguinte e desconecta o cliente para reconectar', :aggregate_failures do
    expect_any_instance_of(Conexao).to receive(:desconectar) # rubocop:disable RSpec/AnyInstance

    liberar

    expect(response).to redirect_to('/sac')
    expect(response).to have_http_status(:see_other)
    expect(response.headers['Cache-Control']).to eq('no-store')
    expect(Excecao.sole).to have_attributes(
      contrato_id: contrato.id, fatura_id: fatura.id, tipo: 'Desbloqueio',
      valido_ate: Date.new(2026, 3, 11), usuario: 'SAC'
    )
    expect(conexao.reload.bloqueado).to be(false)
    expect(acessar).to include('Conexão liberada até 11/03 às 23:59', 'Aguarde cerca de 1 minuto')
    expect(response.body).not_to include(botao)
  end

  it 'recusa o segundo uso, mesmo depois de vencido o prazo' do
    liberar
    liberar
    expect(Excecao.count).to eq(1)

    viajar_para('2026-03-12 09:00')
    SuspensaoAutomaticaJob.perform_now
    liberar

    expect(Excecao.count).to eq(1)
    expect(conexao.reload.bloqueado).to be(true)
  end

  it 'bloqueia de novo quando o prazo vence' do
    liberar

    viajar_para('2026-03-11 23:59')
    SuspensaoAutomaticaJob.perform_now
    expect(conexao.reload.bloqueado).to be(false)

    viajar_para('2026-03-12 00:05')
    SuspensaoAutomaticaJob.perform_now
    expect(conexao.reload.bloqueado).to be(true)
    expect(acessar).to include('A liberação temporária já foi usada')
    expect(response.body).not_to include(botao)
  end

  it 'continua desbloqueado depois do pagamento' do
    liberar
    viajar_para('2026-03-11 10:00')
    Fatura.find(fatura.id).update!(liquidacao: Date.current, meio_liquidacao: :RetornoBancario)

    viajar_para('2026-03-12 09:00')
    SuspensaoAutomaticaJob.perform_now

    expect(conexao.reload.bloqueado).to be(false)
    expect(acessar).to include('Sua conexão não está suspensa')
  end

  it 'é desbloqueado pelo pagamento sem usar a liberação' do
    Fatura.find(fatura.id).update!(liquidacao: Date.current, meio_liquidacao: :RetornoBancario)

    expect(conexao.reload.bloqueado).to be(false)
  end

  context 'com várias faturas vencidas' do
    let!(:outra) { fatura_para(contrato, vencimento: Date.new(2026, 1, 10)) }

    it 'registra todas em um só pedido' do
      liberar

      expect(Excecao.pluck(:fatura_id)).to contain_exactly(fatura.id, outra.id)
    end

    it 'não encadeia outra liberação quando uma delas já foi usada' do
      contrato.excecoes.create!(tipo: :Desbloqueio, valido_ate: Date.new(2026, 3, 1), fatura: outra)

      expect(acessar).to include('Há 2 faturas em aberto', 'A liberação temporária já foi usada')
      expect(response.body).not_to include(botao)
      liberar
      expect(Excecao.count).to eq(1)
      expect(conexao.reload.bloqueado).to be(true)
    end

    it 'não registra nenhuma quando o índice único recusa uma delas' do
      contrato.excecoes.create!(tipo: :Desbloqueio, valido_ate: Date.new(2026, 3, 1), fatura: outra)
      allow(Excecao).to receive(:exists?).and_return(false)

      liberar

      expect(response).to redirect_to('/sac')
      expect(Excecao.count).to eq(1)
      expect(conexao.reload.bloqueado).to be(true)
    end
  end

  context 'quando a equipe substitui a fatura depois da liberação' do
    def vencer_o_prazo
      viajar_para('2026-03-12 09:00')
      SuspensaoAutomaticaJob.perform_now
    end

    it 'não libera de novo pelo mesmo débito, com outro valor' do
      liberar
      vencer_o_prazo
      Fatura.where(id: fatura.id).update_all(registro_id: create(:retorno).id) # rubocop:disable Rails/SkipsModelValidations
      nova = Faturas::AtualizarValorService.call(fatura: Fatura.find(fatura.id), novo_valor: 90)
      expect(nova.id).not_to eq(fatura.id)

      expect(acessar).to include('A liberação temporária já foi usada')
      expect { liberar }.not_to change(Excecao, :count)
    end

    it 'não libera de novo quando a fatura é excluída e gerada outra vez' do
      liberar
      vencer_o_prazo
      Fatura.find(fatura.id).destroy!
      fatura_para(contrato, vencimento: fatura.vencimento)

      expect { liberar }.not_to change(Excecao, :count)
      expect(conexao.reload.bloqueado).to be(true)
    end

    it 'libera por uma fatura que só venceu depois da liberação anterior' do
      liberar
      Fatura.find(fatura.id).update!(liquidacao: Date.current, meio_liquidacao: :RetornoBancario)
      nova = fatura_para(contrato, vencimento: Date.new(2026, 3, 10))
      viajar_para('2026-04-01 09:00')
      SuspensaoAutomaticaJob.perform_now

      expect { liberar }.to change(Excecao, :count).by(1)
      expect(Excecao.last.fatura_id).to eq(nova.id)
    end
  end

  shared_examples 'sem liberação' do |texto|
    it 'não mostra o botão, nem aceita o pedido' do
      expect(acessar('/sac?confirmar=1')).to include(texto)
      expect(response.body).not_to include(botao)
      expect(response.body).not_to include('Sim, liberar agora')

      expect { liberar }.not_to change(Excecao, :count)
      expect(conexao.reload.bloqueado).to be(true)
    end
  end

  context 'com um bloqueio manual' do
    before { contrato.excecoes.create!(tipo: :Bloqueio, valido_ate: Date.new(2026, 4, 1)) }

    it_behaves_like 'sem liberação', 'Fale com a gente para resolver'
  end

  context 'com o contrato cancelado' do
    before { contrato.update_columns(cancelamento: Date.new(2026, 3, 1)) } # rubocop:disable Rails/SkipsModelValidations

    it_behaves_like 'sem liberação', 'Fale com a gente para resolver'
  end

  context 'com a conexão fora do bloqueio automático' do
    before { conexao.update_columns(auto_bloqueio: false) } # rubocop:disable Rails/SkipsModelValidations

    it_behaves_like 'sem liberação', 'Fale com a gente para resolver'
  end

  context 'com atraso que ainda não suspende, bloqueada à mão' do
    let!(:fatura) { fatura_para(contrato, vencimento: Date.new(2026, 3, 1)) }

    it_behaves_like 'sem liberação', 'Fale com a gente para resolver'
  end

  context 'sem fatura vencida' do
    let!(:fatura) { fatura_para(contrato, vencimento: Date.new(2026, 3, 10)) }

    it_behaves_like 'sem liberação', 'Não há fatura vencida para pagar por aqui'

    it 'não mostra dados de pagamento' do
      expect(acessar).not_to include('R$', 'data-copiar="')
    end
  end

  context 'com o contrato no nome de outra pessoa' do
    before { contrato.update_columns(pessoa_id: create(:pessoa, :fisica).id) } # rubocop:disable Rails/SkipsModelValidations

    it_behaves_like 'sem liberação', 'Não há fatura vencida para pagar por aqui'
  end

  context 'com outro cliente' do
    let(:outro) { contrato_sem_faturas }
    let!(:outra_conexao) { conexao_para(outro, ip: '192.0.2.20', bloqueado: true) }
    let!(:outra_fatura) { fatura_para(outro, vencimento: Date.new(2026, 2, 5), valor: 321.45) }

    it 'não aceita contrato, conexão nem fatura vindos por parâmetro' do
      parametros = { contrato_id: outro.id, conexao_id: outra_conexao.id, fatura_id: outra_fatura.id }

      liberar(params: parametros, headers: { 'X-Forwarded-For' => '192.0.2.20' })

      expect(Excecao.pluck(:fatura_id)).to eq([fatura.id])
      expect(outra_conexao.reload.bloqueado).to be(true)
      expect(acessar("/sac?#{parametros.to_query}")).not_to include('321,45', '05/02/2026')
    end

    it 'não libera a partir de um endereço desconhecido' do
      expect { liberar(origem: '198.51.100.1', headers: { 'X-Forwarded-For' => origem_do_cliente }) }
        .not_to change(Excecao, :count)
    end
  end

  context 'quando a conexão não pode ser atualizada' do
    before { allow_any_instance_of(Conexao).to receive(:update!).and_raise(StandardError) } # rubocop:disable RSpec/AnyInstance

    it 'avisa o cliente em vez de dizer que liberou' do
      liberar

      expect(acessar).to include('ainda não foi aplicada')
      expect(response.body).not_to include('Conexão liberada', botao)
    end
  end

  context 'com a proteção contra CSRF ligada' do
    around do |exemplo|
      anterior = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      exemplo.run
    ensure
      ActionController::Base.allow_forgery_protection = anterior
    end

    def token_da_pagina
      Nokogiri::HTML(acessar('/sac?confirmar=1')).at_css('form[action="/sac/liberar"] input[name=authenticity_token]')['value']
    end

    it 'recusa o pedido sem token ou com token inválido' do
      acessar('/sac?confirmar=1')

      [{}, { authenticity_token: 'forjado' }].each do |params|
        liberar(params: params)

        expect(response).to redirect_to('/sac?expirou=1#liberar')
        expect(response.headers['Cache-Control']).to eq('no-store')
      end
      expect(Excecao.count).to eq(0)
      expect(conexao.reload.bloqueado).to be(true)
      expect(acessar('/sac?expirou=1')).to include('Não foi possível liberar')
    end

    it 'recusa o pedido vindo de outro site, mesmo com o token' do
      liberar(params: { authenticity_token: token_da_pagina }, headers: { 'Origin' => 'http://outro.example' })

      expect(Excecao.count).to eq(0)
    end

    it 'aceita o pedido feito pela própria página' do
      liberar(params: { authenticity_token: token_da_pagina })

      expect(Excecao.count).to eq(1)
    end
  end
end
