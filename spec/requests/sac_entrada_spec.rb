# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'SAC: entrada por POST', type: :request do
  let(:origem_do_cliente) { '192.0.2.10' }
  let(:contrato) { contrato_sem_faturas }
  let!(:conexao) { conexao_para(contrato, ip: origem_do_cliente, bloqueado: true) }

  around do |exemplo|
    anterior = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    exemplo.run
  ensure
    ActionController::Base.allow_forgery_protection = anterior
  end

  before do
    sem_roteador!
    viajar_para('2026-03-10 21:30')
    fatura_para(contrato, vencimento: Date.new(2026, 2, 10))
  end

  def entrar(origem: origem_do_cliente, headers: {}, **opcoes)
    post '/sac', headers: { 'Origin' => 'http://outro.example' }.merge(headers),
                 env: { 'REMOTE_ADDR' => origem }, **opcoes
  end

  def acessar(origem: origem_do_cliente, headers: {})
    get '/sac', headers: headers, env: { 'REMOTE_ADDR' => origem }
  end

  shared_examples 'redireciona para a página' do |opcoes|
    it 'responde 303 com endereço relativo, sem indicar página expirada' do
      entrar(**opcoes)

      expect(response).to have_http_status(:see_other)
      expect(response.headers['Location']).to eq('/sac')
      expect(response.body).to be_empty
    end
  end

  context 'sem corpo e sem token' do
    it_behaves_like 'redireciona para a página', {}
  end

  context 'com parâmetros de formulário' do
    it_behaves_like 'redireciona para a página', { params: { username: 'cliente', expirou: '1' } }
  end

  context 'com corpo em JSON' do
    it_behaves_like 'redireciona para a página', { params: { evento: 'teste' }, as: :json }
  end

  context 'com corpo em JSON inválido' do
    it_behaves_like 'redireciona para a página',
                    { params: '{invalido', headers: { 'Content-Type' => 'application/json' } }
  end

  form = 'application/x-www-form-urlencoded'
  {
    'com UTF-8 inválido' => { params: "nome=\xFF".b, headers: { 'Content-Type' => form } },
    'com codificação % inválida' => { params: 'nome=%E0%ZZ', headers: { 'Content-Type' => form } },
    'com chaves conflitantes' => { params: 'a=1&a[b]=2', headers: { 'Content-Type' => form } },
    'com multipart malformado' => {
      params: "--x\r\nsem fim", headers: { 'Content-Type' => 'multipart/form-data; boundary=x' }
    },
    'com Content-Type inválido' => { params: 'x', headers: { 'Content-Type' => 'invalido;;/' } },
    'com Accept inválido' => { headers: { 'Accept' => 'invalido;;/' } }
  }.each do |descricao, opcoes|
    context descricao do
      it_behaves_like 'redireciona para a página', opcoes
    end
  end

  describe 'log e banco de dados' do
    let(:log) { StringIO.new }

    # O log da requisição usa Rails.logger; o dos parâmetros, o logger do ActionController
    around do |exemplo|
      anteriores = [Rails.logger, ActionController::Base.logger]
      Rails.logger = ActionController::Base.logger = ActiveSupport::TaggedLogging.new(Logger.new(log))
      exemplo.run
    ensure
      Rails.logger, ActionController::Base.logger = anteriores
    end

    [{}, { as: :json }].each do |formato|
      it "não registra os parâmetros enviados #{formato.empty? ? 'em formulário' : 'em JSON'}" do
        entrar(params: { username: 'usuario-exemplo', pass: 'senha-exemplo' }, **formato)

        expect(log.string).to include('Started POST "/sac"')
        expect(log.string).not_to match(/Parameters|usuario-exemplo|senha-exemplo/)
      end
    end

    it 'não procura a conexão nem consulta o banco' do
      allow(Conexoes::IdentificarPorEnderecoService).to receive(:call).and_call_original
      consultas = []
      registrar = ->(*, dados) { consultas << dados[:sql] }

      ActiveSupport::Notifications.subscribed(registrar, 'sql.active_record') { entrar }

      expect(Conexoes::IdentificarPorEnderecoService).not_to have_received(:call)
      expect(consultas).to be_empty
    end
  end

  it 'leva o cliente suspenso à página de suspensão, sem aviso de falha' do
    entrar
    get response.headers['Location'], env: { 'REMOTE_ADDR' => origem_do_cliente }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Liberar para pagar')
    expect(response.body).not_to include('Não foi possível liberar')
  end

  it 'não libera a conexão, mesmo com parâmetros' do
    expect { entrar(params: { confirmar: '1', conexao_id: conexao.id, contrato_id: contrato.id }) }
      .not_to change(Excecao, :count)

    expect(conexao.reload.bloqueado).to be(true)
  end

  it 'não permite armazenar nem indexar a resposta' do
    entrar

    expect(response.headers['Cache-Control']).to eq('no-store')
    expect(response.headers['X-Robots-Tag']).to eq('noindex, nofollow')
  end

  it 'leva o endereço desconhecido à página genérica' do
    entrar(origem: '198.51.100.1')
    expect(response).to have_http_status(:see_other)
    expect(response.headers['Location']).to eq('/sac')

    acessar(origem: '198.51.100.1')
    expect(response.body).to include('Não conseguimos identificar sua conexão')
  end

  it 'continua recusando a liberação sem token' do
    post '/sac/liberar', env: { 'REMOTE_ADDR' => origem_do_cliente }

    expect(response).to redirect_to('/sac?expirou=1#liberar')
    expect(Excecao.count).to eq(0)
    expect(conexao.reload.bloqueado).to be(true)
  end

  it 'responde 406 a quem pede a página em JSON' do
    acessar(headers: { 'Accept' => 'application/json' })

    expect(response).to have_http_status(:not_acceptable)
    expect(response.body).to be_empty
    expect(response.headers['Cache-Control']).to eq('no-store')
  end
end
