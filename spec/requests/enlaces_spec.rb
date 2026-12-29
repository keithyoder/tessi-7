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

    { 'Radio' => 'Concentrador Alfa ↔ Setor Beta', 'Fibra' => 'Concentrador Gama ↔ Setor Delta' }.each do |tecnologia, nome|
      it "filtra por #{tecnologia} com o valor oferecido pelo formulário" do
        get '/enlaces'
        valor = pagina.css('select[name="q[tecnologia_eq]"] option').find { |o| o.text.strip == tecnologia }['value']

        get '/enlaces', params: { q: { tecnologia_eq: valor } }

        expect(nomes_listados).to eq([nome])
      end
    end

    it 'lista os enlaces mais novos primeiro' do
      enlace.update!(created_at: 1.day.ago)
      outro_enlace.update!(created_at: 2.days.ago)

      get '/enlaces'

      expect(nomes_listados).to eq(['Concentrador Alfa ↔ Setor Beta', 'Concentrador Gama ↔ Setor Delta'])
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
      create(:enlace, infraestrutura_a: create(:ponto, nome: 'Setor Teta', ip: '192.0.2.9'),
                      infraestrutura_b: servidor)

      abrir_aba({ servidor_id: servidor.id }, "servidor_#{servidor.id}_enlaces")

      expect(nomes_listados).to contain_exactly('Concentrador Alfa ↔ Setor Beta', 'Setor Teta ↔ Concentrador Alfa')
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

    it 'mostra uma só vez o enlace com o mesmo servidor nas duas pontas' do
      repetido = create(:servidor, nome: 'Concentrador Iota', ip: '192.0.2.10')
      create(:enlace, infraestrutura_a: repetido, infraestrutura_b: repetido)

      abrir_aba({ servidor_id: repetido.id }, "servidor_#{repetido.id}_enlaces")

      expect(nomes_listados).to eq(['Concentrador Iota ↔ Concentrador Iota'])
    end

    it 'oferece a criação de um novo enlace fora do frame da aba' do
      abrir_aba({ servidor_id: servidor.id }, "servidor_#{servidor.id}_enlaces")

      expect(pagina.at_css("a[href='/enlaces/new']")['data-turbo-frame']).to eq('_top')
    end
  end

  describe 'páginas que embutem a aba' do
    before do
      ping = instance_double(Net::Ping::External, ping?: false)
      allow(Net::Ping::External).to receive(:new).and_return(ping)
    end

    it 'carrega sob demanda os enlaces na página do servidor' do
      get "/servidores/#{servidor.id}"

      frame = pagina.at_css("turbo-frame#servidor_#{servidor.id}_enlaces")
      expect(frame.to_h).to include('src' => "/enlaces?servidor_id=#{servidor.id}", 'loading' => 'lazy')
    end

    it 'carrega sob demanda os enlaces na página do ponto' do
      get "/pontos/#{ponto.id}"

      frame = pagina.at_css("turbo-frame#ponto_#{ponto.id}_enlaces")
      expect(frame.to_h).to include('src' => "/enlaces?ponto_id=#{ponto.id}", 'loading' => 'lazy')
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

    it 'mostra a descrição do equipamento de cada device' do
      equipamento = create(:equipamento, modelo: 'Rocket M5')
      Devices::Ubiquiti.create!(deviceable: enlace.ponta_a, equipamento: equipamento)

      get "/enlaces/#{enlace.id}"

      rotulo = pagina.css('dt').find { |dt| dt.text.squish == 'Equipamento' }
      expect(rotulo.next_element.text.squish).to eq(equipamento.descricao.squish)
    end

    it 'mostra a cor da fibra, sem os campos de rádio' do
      get "/enlaces/#{outro_enlace.id}"

      expect(cartoes).to eq(
        'Tecnologia' => 'Fibra', 'Cor da fibra' => 'Verde', 'Capacidade' => '—', 'Sinal normal' => '-18.0 dBm'
      )
    end

    it 'mostra a distância de um AirFiberLegado gravada como texto' do
      Devices::AirFiberLegado.create!(deviceable: enlace.ponta_a, distancia: '1500')

      get "/enlaces/#{enlace.id}"

      expect(response.body).to include('1.5 km')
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

    it 'pede a capacidade em bits por segundo' do
      get '/enlaces/new'

      rotulo = pagina.at_css("label[for='enlace_capacidade_bytes']").text.squish
      expect(rotulo).to eq('Capacidade (bits/s)')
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

    it 'vincula o device escolhido' do
      post '/enlaces', params: { enlace: parametros }

      expect(livre.reload.deviceable).to eq(Enlace.last.ponta_a)
    end

    it 'avisa o sucesso' do
      post '/enlaces', params: { enlace: parametros }

      expect(flash[:notice]).to eq('Enlace criado com sucesso.')
    end

    it 'volta ao formulário sem gravar quando é inválido' do
      expect { post '/enlaces', params: { enlace: parametros.merge(capacidade_bytes: '0') } }
        .not_to change(Enlace, :count)

      expect(response).to have_http_status(422)
      expect(valor_do_campo('enlace[observacoes]')).to eq('Enlace de teste')
    end

    it 'cria um enlace de fibra, com a cor e sem o canal' do
      post '/enlaces', params: { enlace: parametros.merge(tecnologia: 'Fibra') }

      expect(Enlace.last).to have_attributes(tecnologia: 'Fibra', fibra_cor: 'azul', canal: nil)
      expect(response).to redirect_to("/enlaces/#{Enlace.last.id}")
    end

    it 'não grava nada no device quando é inválido e mantém a escolha', :aggregate_failures do
      post '/enlaces', params: { enlace: parametros.merge(capacidade_bytes: '0') }

      expect(response).to have_http_status(422)
      expect(livre.reload).to have_attributes(deviceable_type: nil, deviceable_id: nil)
      expect(valor_do_campo('enlace[extremidades_attributes][0][device_id]')).to eq(livre.id.to_s)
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
      enlace.ponta_b.update!(ip: '192.0.2.31')

      get "/enlaces/#{enlace.id}/edit"

      expect(response).to have_http_status(:ok)
      expect(valor_do_campo('enlace[tecnologia]')).to eq('Radio')
      expect(valor_do_campo('enlace[canal]')).to eq('36')
      expect(valor_do_campo('enlace[capacidade_bytes]')).to eq('300000000')
      expect(valor_do_campo('enlace[observacoes]')).to eq('Antena de teste')
      expect(valor_do_campo('enlace[sinal_normal]')).to eq('-55.5')
      expect(valor_do_campo('enlace[extremidades_attributes][1][ip]')).to eq('192.0.2.31')
      tipos = pagina.css('select[data-extremidade-target=tipo]').map { |select| select.at_css('[selected]')['value'] }
      expect(tipos).to eq(%w[Servidor Ponto])
      expect(valor_do_campo('enlace[extremidades_attributes][0][infraestrutura_id]')).to eq(servidor.id.to_s)
      expect(valor_do_campo('enlace[extremidades_attributes][1][infraestrutura_type]')).to eq('Ponto')
      expect(valor_do_campo('enlace[extremidades_attributes][1][infraestrutura_id]')).to eq(ponto.id.to_s)
      expect(valor_do_campo('enlace[extremidades_attributes][0][device_id]')).to eq(vinculado.id.to_s)
      expect(opcoes_de_device(0)).to eq([livre.id, vinculado.id])
    end
  end

  describe 'GET /enlaces/:id/edit de um enlace de fibra' do
    it 'preenche a cor da fibra' do
      get "/enlaces/#{outro_enlace.id}/edit"

      expect(valor_do_campo('enlace[tecnologia]')).to eq('Fibra')
      expect(valor_do_campo('enlace[fibra_cor]')).to eq('verde')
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
      expect(flash[:notice]).to eq('Enlace atualizado com sucesso.')
      expect(enlace.reload.canal).to eq('44')
      expect(enlace.ponta_b).to have_attributes(infraestrutura: novo_ponto, ip: IPAddr.new('192.0.2.30'))
    end

    it 'vincula um device livre' do
      livre = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01')

      atualizar(ponta_a: { device_id: livre.id })

      expect(livre.reload.deviceable).to eq(enlace.ponta_a)
    end

    it 'desvincula o device quando o campo vem vazio' do
      device = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01', deviceable: enlace.ponta_a)

      atualizar(ponta_a: { device_id: '' })

      expect(device.reload).to have_attributes(deviceable_type: nil, deviceable_id: nil)
    end

    it 'troca o device de uma ponta' do
      antigo = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01', deviceable: enlace.ponta_a)
      outro = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:02')

      atualizar(ponta_a: { device_id: outro.id })

      expect(outro.reload.deviceable).to eq(enlace.ponta_a)
      expect(antigo.reload.deviceable).to be_nil
    end

    it 'não toma o device de um elemento de rede', :aggregate_failures do
      elemento = create(:switch)
      do_elemento = create(:generico_device, deviceable: elemento)
      atual = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01', deviceable: enlace.ponta_a)

      atualizar({ canal: '44' }, ponta_a: { device_id: do_elemento.id })

      expect(response).to have_http_status(422)
      expect(pagina.at_css('.invalid-feedback').text).to include('não está disponível: pertence a um elemento de rede')
      expect(valor_do_campo('enlace[extremidades_attributes][0][device_id]')).to eq(atual.id.to_s)
      expect(do_elemento.reload.deviceable).to eq(elemento)
      expect(atual.reload.deviceable).to eq(enlace.ponta_a)
      expect(enlace.reload.canal).to eq('36')
    end

    it 'troca os devices entre as duas pontas' do
      de_a = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01', deviceable: enlace.ponta_a)
      de_b = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:02', deviceable: enlace.ponta_b)

      atualizar(ponta_a: { device_id: de_b.id }, ponta_b: { device_id: de_a.id })

      expect(de_b.reload.deviceable).to eq(enlace.ponta_a)
      expect(de_a.reload.deviceable).to eq(enlace.ponta_b)
    end

    it 'não grava nada quando é inválido' do
      livre = Devices::Ubiquiti.create!(mac: '02:00:00:00:00:01')

      atualizar({ capacidade_bytes: '0', canal: '44' }, ponta_a: { device_id: livre.id })

      expect(response).to have_http_status(422)
      expect(enlace.reload).to have_attributes(canal: '36', capacidade_bytes: 300_000_000)
      expect(livre.reload).to have_attributes(deviceable_type: nil, deviceable_id: nil)
    end

    it 'não permite atualizar sem permissão' do
      enlace
      sign_in create(:user, :tecnico_n1)

      atualizar({ canal: '44' })

      expect(response).to redirect_to('/')
      expect(enlace.reload.canal).to eq('36')
    end

    it 'altera a cor de um enlace de fibra' do
      patch "/enlaces/#{outro_enlace.id}", params: { enlace: { fibra_cor: 'azul' } }

      expect(outro_enlace.reload.fibra_cor).to eq('azul')
    end
  end

  describe 'DELETE /enlaces/:id' do
    before { enlace }

    it 'exclui o enlace e as pontas, mantendo o device', :aggregate_failures do
      device = Devices::Ubiquiti.create!(deviceable: enlace.ponta_a)

      expect { delete "/enlaces/#{enlace.id}" }
        .to change(Enlace, :count).by(-1)
        .and change(EnlaceExtremidade, :count).by(-2)
      expect(device.reload.deviceable_id).to be_nil
      expect(response).to redirect_to('/enlaces')
      expect(flash[:notice]).to eq('Enlace removido com sucesso.')
    end

    it 'não permite excluir sem permissão' do
      sign_in create(:user, :tecnico_n2)

      expect { delete "/enlaces/#{enlace.id}" }.not_to change(Enlace, :count)
      expect(response).to redirect_to('/')
    end
  end
end
