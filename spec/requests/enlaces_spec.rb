# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Enlaces', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:servidor) { create(:servidor, nome: 'Concentrador Alfa', ip: '192.0.2.1') }
  let(:ponto) { create(:ponto, nome: 'Setor Beta', ip: '192.0.2.2', servidor: servidor) }
  let(:enlace) do
    create(:enlace, infraestrutura_a: servidor, infraestrutura_b: ponto, canal: '36',
                    capacidade_bytes: 300_000_000, sinal_normal: -55.5, observacoes: 'Antena de teste')
  end
  let(:outro_enlace) do
    create(:enlace, :fibra, sinal_normal: -18,
                            infraestrutura_a: create(:servidor, nome: 'Concentrador Gama', ip: '192.0.2.3'),
                            infraestrutura_b: create(:ponto, nome: 'Setor Delta', ip: '192.0.2.4'))
  end

  before { sign_in create(:user, :admin) }

  def pagina
    response.parsed_body
  end

  def linhas_da_tabela
    pagina.css('table tbody tr').map { |tr| tr.css('td').map { |td| td.text.squish } }
  end

  def nomes_listados
    linhas_da_tabela.map(&:first)
  end

  # Valor de um campo do formulário, pelo nome
  def valor_do_campo(nome)
    campo = pagina.at_css("[name='#{nome}']:not([disabled])")
    return campo.at_css('option[selected]')&.[]('value') if campo.name == 'select'

    campo.name == 'textarea' ? campo.text.strip : campo['value']
  end

  def opcoes_de_device(indice)
    opcoes = pagina.css("select[name='enlace[extremidades_attributes][#{indice}][device_id]'] option")
    opcoes.filter_map { |opcao| opcao['value'].presence&.to_i }
  end

  def cartoes
    pagina.css('.card-body').filter_map do |corpo|
      rotulo = corpo.at_css('.text-muted.small')
      [rotulo.text.squish, corpo.at_css('.fs-5').text.squish] if rotulo
    end.to_h
  end

  def ponta(posicao, infraestrutura, extras = {})
    { posicao: posicao, infraestrutura_type: infraestrutura.class.name, infraestrutura_id: infraestrutura.id,
      ip: '', device_id: '' }.merge(extras)
  end

  describe 'GET /enlaces' do
    before do
      enlace
      outro_enlace
    end

    it 'lista todos os enlaces na página completa' do
      get '/enlaces'

      expect(response).to have_http_status(:ok)
      expect(nomes_listados).to contain_exactly('Concentrador Alfa ↔ Setor Beta', 'Concentrador Gama ↔ Setor Delta')
      expect(response.body).to match(/2\s+enlaces encontrados/)
      expect(pagina.at_css('turbo-frame#enlaces_index')).to be_present
    end

    it 'mostra as leituras do device em um enlace de rádio e a cor em um de fibra' do
      create(:equipamento, modelo: 'Rocket M5')
      Devices::Ubiquiti.create!(deviceable: enlace.ponta_a, ssid: 'ptp-exemplo', frequencia: '5180',
                                signal: -60, equipamento: Equipamento.last)

      get '/enlaces'

      expect(linhas_da_tabela).to contain_exactly(
        ['Concentrador Alfa ↔ Setor Beta', 'Radio', 'ptp-exemplo', '5180 MHz', Equipamento.last.descricao.squish,
         '—', '-60 dBm'],
        ['Concentrador Gama ↔ Setor Delta', 'Fibra', 'Verde', '—', '—', '—', '-18.0 dBm']
      )
    end

    # Comportamento atual, um defeito: o Ransack converte "Radio" para o inteiro 0
    # e o filtro de tecnologia não encontra nada.
    %w[Radio Fibra].each do |tecnologia|
      it "não encontra nenhum enlace ao filtrar por #{tecnologia}" do
        get '/enlaces', params: { q: { tecnologia_eq: tecnologia } }

        expect(response).to have_http_status(:ok)
        expect(nomes_listados).to eq([])
      end
    end

    it 'mostra 12 enlaces por página' do
      create_list(:enlace, 10)
      create(:enlace)

      get '/enlaces'
      expect(linhas_da_tabela.size).to eq(12)

      get '/enlaces', params: { page: 2 }
      expect(linhas_da_tabela.size).to eq(1)
    end
  end

  describe 'aba de um Servidor ou de um Ponto' do
    let(:outro_ponto) { create(:ponto, nome: 'Setor Epsilon', ip: '192.0.2.5', servidor: servidor) }
    let(:enlace_so_no_ponto) do
      create(:enlace, infraestrutura_a: outro_ponto,
                      infraestrutura_b: create(:ponto, nome: 'Setor Zeta', ip: '192.0.2.6'))
    end

    before do
      enlace
      outro_enlace
      enlace_so_no_ponto
    end

    def abrir_aba(parametros, frame)
      get '/enlaces', params: parametros, headers: { 'Turbo-Frame' => frame }
    end

    it 'lista só os enlaces do servidor, em qualquer das pontas, sem layout' do
      abrir_aba({ servidor_id: servidor.id }, "servidor_#{servidor.id}_enlaces")

      expect(nomes_listados).to eq(['Concentrador Alfa ↔ Setor Beta'])
      expect(pagina.at_css("turbo-frame#servidor_#{servidor.id}_enlaces")).to be_present
      expect(response.body).not_to include('<!DOCTYPE', 'enlaces encontrados', 'q[tecnologia_eq]')
    end

    it 'lista só os enlaces do ponto, inclusive quando ele é a ponta B' do
      abrir_aba({ ponto_id: ponto.id }, "ponto_#{ponto.id}_enlaces")

      expect(nomes_listados).to eq(['Concentrador Alfa ↔ Setor Beta'])
      expect(pagina.at_css("turbo-frame#ponto_#{ponto.id}_enlaces")).to be_present
    end

    it 'lista só os enlaces do ponto quando ele é a ponta A' do
      abrir_aba({ ponto_id: outro_ponto.id }, "ponto_#{outro_ponto.id}_enlaces")

      expect(nomes_listados).to eq(['Setor Epsilon ↔ Setor Zeta'])
    end

    # O id do ponto pode coincidir com o de um servidor: o tipo também filtra
    it 'não confunde ponto com servidor de mesmo id' do
      sem_enlace = create(:ponto, id: servidor.id + 100_000, servidor: servidor)
      homonimo = create(:servidor, id: sem_enlace.id)
      do_servidor = create(:enlace, infraestrutura_a: homonimo)

      abrir_aba({ ponto_id: sem_enlace.id }, "ponto_#{sem_enlace.id}_enlaces")
      expect(nomes_listados).to eq([])

      abrir_aba({ servidor_id: homonimo.id }, "servidor_#{homonimo.id}_enlaces")
      expect(nomes_listados).to eq([do_servidor.reload.to_s])
    end

    it 'oferece a criação de um novo enlace' do
      abrir_aba({ servidor_id: servidor.id }, "servidor_#{servidor.id}_enlaces")

      expect(pagina.at_css("a[href='/enlaces/new']")).to be_present
    end
  end

  describe 'GET /enlaces/:id' do
    it 'mostra os dados do enlace de rádio e das duas pontas', :aggregate_failures do
      create(:equipamento, modelo: 'Rocket M5')
      enlace.ponta_a.update!(ip: '192.0.2.11')
      Devices::Ubiquiti.create!(deviceable: enlace.ponta_a, mac: '02:00:00:00:00:01', ssid: 'ptp-exemplo',
                                frequencia: '5180', canal_tamanho: 40, distancia: 2500, signal: -60,
                                tx_rate: 150_000_000, rx_rate: 130_000_000, equipamento: Equipamento.last)

      get "/enlaces/#{enlace.id}"

      expect(response).to have_http_status(:ok)
      expect(pagina.at_css('h1').text).to eq('Concentrador Alfa ↔ Setor Beta')
      expect(cartoes).to eq(
        'Tecnologia' => 'Radio', 'Canal' => '5180 MHz (40)', 'SSID' => 'ptp-exemplo', 'Distância' => '2.5 km',
        'Taxa (TX / RX)' => '150 Mbps / 130 Mbps', 'Capacidade' => '300 Mb', 'Sinal normal' => '-55.5 dBm'
      )
      texto = pagina.text.squish
      expect(texto).to include(
        'Ponta A', '192.0.2.11', '02:00:00:00:00:01', '-60 dBm', 'Ponta B', 'Antena de teste'
      )
      expect(pagina.css('dd .badge').map(&:text)).to eq(['Concentrador', 'Ponto de Acesso'])
      expect(pagina.at_css("a[href='/servidores/#{servidor.id}']")).to be_present
      expect(pagina.at_css("a[href='/pontos/#{ponto.id}']")).to be_present
      expect(pagina.at_css("a[href='https://192.0.2.11']")).to be_present
    end

    it 'mostra a cor da fibra, sem os campos de rádio' do
      get "/enlaces/#{outro_enlace.id}"

      expect(cartoes).to eq(
        'Tecnologia' => 'Fibra', 'Cor da fibra' => 'Verde', 'Capacidade' => '—', 'Sinal normal' => '-18.0 dBm'
      )
    end

    # Ver a spec de Enlace#distancia_atual: a página inteira quebra
    it 'quebra quando o device da ponta A é um AirFiberLegado com distância' do
      Devices::AirFiberLegado.create!(deviceable: enlace.ponta_a, distancia: '1500')

      expect { get "/enlaces/#{enlace.id}" }.to raise_error(ActionView::Template::Error, /comparison of String/)
    end
  end

  describe 'GET /enlaces/new' do
    it 'monta o formulário com as duas pontas e só os devices livres', :aggregate_failures do
      livre = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01')
      Devices::Ubiquiti.create!(mac: '02:00:00:00:00:02', deviceable: ponto)

      get '/enlaces/new'

      expect(response).to have_http_status(:ok)
      expect(valor_do_campo('enlace[extremidades_attributes][0][posicao]')).to eq('A')
      expect(valor_do_campo('enlace[extremidades_attributes][1][posicao]')).to eq('B')
      # o campo oculto sai vazio; o JavaScript o preenche com o tipo escolhido
      expect(valor_do_campo('enlace[extremidades_attributes][0][infraestrutura_type]')).to be_nil
      expect(opcoes_de_device(0)).to eq([livre.id])
      expect(opcoes_de_device(1)).to eq([livre.id])
    end
  end

  describe 'POST /enlaces' do
    let(:livre) { Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01') }
    let(:parametros) do
      {
        tecnologia: 'Radio', canal: '40', fibra_cor: 'azul', capacidade_bytes: '450000000',
        sinal_normal: '-61.25', observacoes: 'Enlace de teste',
        extremidades_attributes: {
          '0' => ponta('A', servidor, ip: '192.0.2.21', device_id: livre.id),
          '1' => ponta('B', ponto, ip: '192.0.2.22')
        }
      }
    end

    it 'cria o enlace e as duas pontas' do
      expect { post '/enlaces', params: { enlace: parametros } }
        .to change(Enlace, :count).by(1).and change(EnlaceExtremidade, :count).by(2)

      criado = Enlace.last
      expect(response).to redirect_to("/enlaces/#{criado.id}")
      expect(criado).to have_attributes(
        tecnologia: 'Radio', canal: '40', fibra_cor: nil, capacidade_bytes: 450_000_000,
        sinal_normal: -61.25, observacoes: 'Enlace de teste'
      )
      expect(criado.ponta_a).to have_attributes(infraestrutura: servidor, ip: IPAddr.new('192.0.2.21'))
      expect(criado.ponta_b).to have_attributes(infraestrutura: ponto, ip: IPAddr.new('192.0.2.22'), device: nil)
    end

    # Comportamento atual, um defeito: o device_id grava o device antes de a ponta
    # existir. O enlace é criado, mas o device fica sem vínculo (só com o tipo).
    it 'não vincula o device escolhido' do
      post '/enlaces', params: { enlace: parametros }

      expect(Enlace.last.ponta_a.device).to be_nil
      expect(livre.reload).to have_attributes(deviceable_type: 'EnlaceExtremidade', deviceable_id: nil)
    end

    # Comportamento atual: não há tradução para a mensagem de sucesso
    it 'avisa o sucesso com o texto de tradução ausente' do
      post '/enlaces', params: { enlace: parametros }

      expect(flash[:notice]).to match(/translation missing.*pt-BR\.enlaces\.create\.sucesso/im)
    end

    it 'volta ao formulário sem gravar quando é inválido' do
      expect { post '/enlaces', params: { enlace: parametros.merge(capacidade_bytes: '0') } }
        .not_to change(Enlace, :count)

      expect(response).to have_http_status(422)
      expect(valor_do_campo('enlace[observacoes]')).to eq('Enlace de teste')
    end

    it 'não permite criar sem permissão' do
      sign_in create(:user, :tecnico_n1)

      expect { post '/enlaces', params: { enlace: parametros } }.not_to change(Enlace, :count)
      expect(response).to redirect_to('/')
    end
  end

  describe 'GET /enlaces/:id/edit' do
    it 'preenche o formulário e oferece os devices livres e os do próprio enlace', :aggregate_failures do
      livre = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01')
      vinculado = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:02', deviceable: enlace.ponta_a)
      Devices::Ubiquiti.create!(mac: '02:00:00:00:00:03', deviceable: create(:ponto, ip: '192.0.2.7'))

      get "/enlaces/#{enlace.id}/edit"

      expect(response).to have_http_status(:ok)
      expect(valor_do_campo('enlace[tecnologia]')).to eq('Radio')
      expect(valor_do_campo('enlace[canal]')).to eq('36')
      expect(valor_do_campo('enlace[capacidade_bytes]')).to eq('300000000')
      expect(valor_do_campo('enlace[observacoes]')).to eq('Antena de teste')
      expect(valor_do_campo('enlace[extremidades_attributes][0][infraestrutura_id]')).to eq(servidor.id.to_s)
      expect(valor_do_campo('enlace[extremidades_attributes][1][infraestrutura_type]')).to eq('Ponto')
      expect(valor_do_campo('enlace[extremidades_attributes][1][infraestrutura_id]')).to eq(ponto.id.to_s)
      expect(valor_do_campo('enlace[extremidades_attributes][0][device_id]')).to eq(vinculado.id.to_s)
      expect(opcoes_de_device(0)).to eq([livre.id, vinculado.id])
    end
  end

  describe 'PATCH /enlaces/:id' do
    let(:novo_ponto) { create(:ponto, nome: 'Setor Eta', ip: '192.0.2.8', servidor: servidor) }

    def atualizar(extra = {}, ponta_a: {}, ponta_b: {})
      patch "/enlaces/#{enlace.id}", params: {
        enlace: {
          tecnologia: 'Radio',
          extremidades_attributes: {
            '0' => ponta('A', servidor, ponta_a.reverse_merge(id: enlace.ponta_a.id)),
            '1' => ponta('B', ponto, ponta_b.reverse_merge(id: enlace.ponta_b.id))
          }
        }.merge(extra)
      }
    end

    it 'atualiza o enlace e as pontas sem criar outras' do
      enlace

      expect do
        atualizar({ canal: '44' }, ponta_b: { infraestrutura_id: novo_ponto.id, ip: '192.0.2.30' })
      end.not_to change(EnlaceExtremidade, :count)

      expect(response).to redirect_to("/enlaces/#{enlace.id}")
      expect(flash[:notice]).to match(/translation missing.*pt-BR\.enlaces\.update\.sucesso/im)
      expect(enlace.reload.canal).to eq('44')
      expect(enlace.ponta_b).to have_attributes(infraestrutura: novo_ponto, ip: IPAddr.new('192.0.2.30'))
    end

    it 'vincula um device livre' do
      livre = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01')

      atualizar(ponta_a: { device_id: livre.id })

      expect(livre.reload.deviceable).to eq(enlace.ponta_a)
    end

    # Comportamento atual: escolher "Nenhum" não desvincula
    it 'mantém o device quando o campo vem vazio' do
      device = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01', deviceable: enlace.ponta_a)

      atualizar(ponta_a: { device_id: '' })

      expect(device.reload.deviceable).to eq(enlace.ponta_a)
    end

    # Comportamento atual, um defeito: trocar o device de uma ponta dá erro 500
    it 'quebra ao trocar o device de uma ponta' do
      Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01', deviceable: enlace.ponta_a)
      outro = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:02')

      expect { atualizar(ponta_a: { device_id: outro.id }) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it 'não grava nada quando é inválido' do
      livre = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01')

      atualizar({ capacidade_bytes: '0', canal: '44' }, ponta_a: { device_id: livre.id })

      expect(response).to have_http_status(422)
      expect(enlace.reload).to have_attributes(canal: '36', capacidade_bytes: 300_000_000)
      expect(livre.reload).to have_attributes(deviceable_type: nil, deviceable_id: nil)
    end
  end
end
