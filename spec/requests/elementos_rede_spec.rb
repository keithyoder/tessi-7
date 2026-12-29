# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Elementos de rede', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:cargo) { :admin }
  let(:equipamento) { create(:equipamento, fabricante: 'Fabricante Exemplo', modelo: 'SW-24', tipo: :Switch) }

  before { sign_in create(:user, cargo) }

  def pagina
    response.parsed_body
  end

  def nomes_listados
    pagina.css('table tbody .fw-semibold').map { |nome| nome.text.squish }
  end

  def campo(nome)
    pagina.at_css("[name='elemento_rede[#{nome}]']:not([type=hidden])")
  end

  def opcoes(nome)
    campo(nome).css('option').to_h { |opcao| [opcao['value'], opcao.text.squish] }
  end

  def selecionado(nome)
    campo(nome).at_css('option[selected]')&.[]('value')
  end

  def criar(**atributos)
    post '/elementos_rede', params: { elemento_rede: atributos }
  end

  def atualizar(elemento, **atributos)
    patch "/elementos_rede/#{elemento.id}", params: { elemento_rede: atributos }
  end

  describe 'permissões por cargo' do
    let!(:elemento) { create(:switch, nome: 'Switch Alfa') }

    %i[admin tecnico_n2].each do |permitido|
      context "com o cargo #{permitido}" do
        let(:cargo) { permitido }

        it 'consulta, cria, edita e exclui', :aggregate_failures do
          get '/elementos_rede'
          expect(pagina.at_css("a[href='/elementos_rede/new']")).to be_present

          get "/elementos_rede/#{elemento.id}"
          expect(pagina.at_css("a[href='/elementos_rede/#{elemento.id}/edit']")).to be_present
          expect(pagina.at_css('a[data-turbo-method=delete][data-turbo-confirm]')).to be_present

          ['/elementos_rede/new', "/elementos_rede/#{elemento.id}/edit"].each do |caminho|
            get caminho
            expect(response).to have_http_status(:ok)
          end

          expect { criar(type: 'Olt', nome: 'OLT Beta') }.to change(Olt, :count).by(1)
          atualizar(elemento, nome: 'Switch Gama')
          expect(elemento.reload.nome).to eq('Switch Gama')
          expect { delete "/elementos_rede/#{elemento.id}" }.to change(Switch, :count).by(-1)
        end
      end
    end

    %i[tecnico_n1 financeiro_n1 financeiro_n2].each do |leitor|
      context "com o cargo #{leitor}" do
        let(:cargo) { leitor }

        it 'só consulta', :aggregate_failures do
          get '/elementos_rede'
          expect(nomes_listados).to eq(['Switch Alfa'])
          expect(pagina.at_css("a[href='/elementos_rede/new']")).to be_nil

          get "/elementos_rede/#{elemento.id}"
          expect(response).to have_http_status(:ok)
          expect(pagina.at_css("a[href$='/edit'], a[data-turbo-method=delete]")).to be_nil

          ['/elementos_rede/new', "/elementos_rede/#{elemento.id}/edit"].each do |caminho|
            get caminho
            expect(response).to redirect_to('/')
          end
          expect { criar(type: 'Olt', nome: 'OLT Beta') }.not_to change(ElementoRede, :count)
          expect(response).to redirect_to('/')
          atualizar(elemento, nome: 'Switch Gama')
          expect(elemento.reload.nome).to eq('Switch Alfa')
          expect { delete "/elementos_rede/#{elemento.id}" }.not_to change(ElementoRede, :count)
          expect(response).to redirect_to('/')
        end
      end
    end

    context 'com o cargo tecnico_campo' do
      let(:cargo) { :tecnico_campo }

      it 'não tem acesso, como nas demais páginas' do
        ['/elementos_rede', "/elementos_rede/#{elemento.id}"].each do |caminho|
          get caminho
          expect(response).to redirect_to('/')
        end
      end
    end

    it 'exige login' do
      sign_out :user

      get '/elementos_rede'

      expect(response).to redirect_to('/users/sign_in')
    end
  end

  describe 'GET /elementos_rede' do
    before do
      create(:switch, nome: 'Nó Alfa', ip: '192.0.2.50')
      create(:olt, nome: 'Nó Beta', ipv6: '2001:db8::60')
      create(:radio, nome: 'Nó Gama', ip: '192.0.2.70')
    end

    def buscar(texto, **filtros)
      get '/elementos_rede', params: { q: { nome_or_ip_string_or_ipv6_string_cont: texto, **filtros } }
      nomes_listados
    end

    it 'lista em ordem alfabética e aparece nos menus' do
      get '/elementos_rede'

      expect(nomes_listados).to eq(['Nó Alfa', 'Nó Beta', 'Nó Gama'])
      expect(pagina.css("nav a[href='/elementos_rede'], #mobileMenu a[href='/elementos_rede']").size).to eq(2)
    end

    it 'busca por nome, IPv4 e IPv6' do
      expect(buscar('beta')).to eq(['Nó Beta'])
      expect(buscar('192.0.2.7')).to eq(['Nó Gama'])
      expect(buscar('2001:db8::60')).to eq(['Nó Beta'])
      expect(buscar('/32')).to eq([])
    end

    it 'filtra pelo tipo com o link oferecido e o mantém na busca' do
      get '/elementos_rede', params: { q: { nome_or_ip_string_or_ipv6_string_cont: 'Nó' } }
      get pagina.css('.btn-group a').find { |link| link.text == 'OLT' }['href']

      expect(nomes_listados).to eq(['Nó Beta'])
      expect(pagina.at_css("form input[name='q[type_eq]']")['value']).to eq('Olt')
      expect(buscar('Alfa', type_eq: 'Olt')).to eq([])
      expect(response.body).to include('Nenhum elemento de rede encontrado')
    end
  end

  describe 'POST /elementos_rede' do
    it 'registra um switch não gerenciável sem device' do
      criar(type: 'Switch', nome: 'Switch Alfa', gerenciavel: '0', ip: '', device_id: '')

      elemento = Switch.last
      expect(response).to redirect_to("/elementos_rede/#{elemento.id}")
      expect(flash[:notice]).to eq('Elemento de rede criado com sucesso.')
      expect(elemento).to have_attributes(nome: 'Switch Alfa', gerenciavel: false, ip: nil, device: nil)
    end

    it 'registra uma OLT sem IP com um novo device genérico, com ou sem MAC', :aggregate_failures do
      { '' => nil, '02-00-00-00-00-ab' => '02:00:00:00:00:AB' }.each do |digitado, gravado|
        criar(type: 'Olt', nome: 'OLT Alfa', ip: '', device_id: 'novo',
              novo_device_equipamento_id: equipamento.id, novo_device_mac: digitado)

        expect(Olt.last.device).to be_a(Devices::Generico).and have_attributes(equipamento: equipamento, mac: gravado)
      end
    end

    it 'grava todos os campos e vincula um device livre' do
      livre = create(:ubiquiti_device, deviceable: nil, mac: '02:00:00:00:00:01')

      criar(type: 'Radio', nome: 'Rádio Alfa', ip: '192.0.2.60', ipv6: '2001:db8::60', ativo: '0', snmp_versao: '2c',
            snmp_porta: '161', observacoes: 'No topo da torre', device_id: livre.id)

      expect(Radio.last).to have_attributes(
        ip: IPAddr.new('192.0.2.60'), ipv6: IPAddr.new('2001:db8::60'), ativo: false, snmp_versao: '2c',
        snmp_porta: 161, observacoes: 'No topo da torre', device: livre
      )
    end

    it 'não instancia uma classe fora da lista', :aggregate_failures do
      ['User', 'ElementoRede', 'Devices::Generico', 'olt', ''].each do |tipo|
        expect { criar(type: tipo, nome: 'Nó Alfa') }.not_to change(ElementoRede, :count)
        expect(response).to have_http_status(422)
        expect(pagina.text).to include('Tipo não está incluído na lista')
      end
    end

    it 'volta ao formulário sem gravar nada e mantém o que foi digitado', :aggregate_failures do
      expect do
        criar(type: 'Olt', nome: '', ip: '192.0.2.999', device_id: 'novo',
              novo_device_equipamento_id: equipamento.id, novo_device_mac: '02:00:00:00:00:01')
      end.not_to change(Device, :count)

      expect(response).to have_http_status(422)
      expect(pagina.text).to include('Nome não pode ficar em branco', 'IP não é um endereço IPv4 válido')
      expect([selecionado('type'), selecionado('device_id')]).to eq(%w[Olt novo])
      expect(selecionado('novo_device_equipamento_id')).to eq(equipamento.id.to_s)
      expect([campo('novo_device_mac')['value'], campo('ip')['value']]).to eq(%w[02:00:00:00:00:01 192.0.2.999])
    end

    it 'exige o modelo e recusa um MAC inválido ou repetido no novo device', :aggregate_failures do
      criar(type: 'Switch', nome: 'Switch Alfa', device_id: 'novo', novo_device_mac: 'xyz')
      expect(pagina.text).to include('Modelo do equipamento não pode ficar em branco', 'MAC não é válido')

      create(:generico_device, mac: '02:00:00:00:00:01')
      criar(type: 'Switch', nome: 'Switch Alfa', device_id: 'novo', novo_device_mac: '02:00:00:00:00:01',
            novo_device_equipamento_id: equipamento.id)
      expect(pagina.text).to include('MAC já está em uso')
      expect(ElementoRede.count).to eq(0)
    end

    it 'não toma o device de outro cadastro nem aceita um inexistente', :aggregate_failures do
      ocupado = create(:generico_device, deviceable: create(:switch))

      [ocupado.id, 0, 'abc'].each do |id|
        expect { criar(type: 'Switch', nome: 'Switch Beta', device_id: id) }.not_to change(Switch, :count)
        expect(pagina.text).to include('Dispositivo não está disponível')
      end
      expect(ocupado.reload.deviceable).to eq(Switch.first)
    end
  end

  describe 'formulário' do
    it 'oferece só os devices livres e o atual' do
      elemento = create(:switch)
      atual = create(:generico_device, deviceable: elemento, equipamento: equipamento, mac: '02:00:00:00:00:01')
      livre = create(:generico_device)
      create(:generico_device, deviceable: create(:olt))

      get "/elementos_rede/#{elemento.id}/edit"

      expect(opcoes('device_id')).to eq(
        '' => 'Nenhum', 'novo' => 'Cadastrar novo dispositivo…',
        atual.id.to_s => '02:00:00:00:00:01 · SW-24 (atual)', livre.id.to_s => "Device ##{livre.id}"
      )
      expect(selecionado('device_id')).to eq(atual.id.to_s)
      expect(campo('type')['disabled']).to be_present
    end
  end

  describe 'PATCH /elementos_rede/:id' do
    let(:elemento) { create(:switch, nome: 'Switch Alfa') }
    let!(:antigo) { create(:ubiquiti_device, deviceable: elemento, mac: '02:00:00:00:00:01') }

    before { DeviceBackup.store(antigo, 'config') }

    it 'troca por um device livre, mantendo o antigo, seus backups e os enlaces', :aggregate_failures do
      livre = create(:generico_device)
      ponta = create(:enlace).ponta_a
      ponta.infraestrutura = elemento
      ponta.save!(validate: false)

      atualizar(elemento, device_id: livre.id)

      expect(flash[:notice]).to eq('Elemento de rede atualizado com sucesso.')
      expect(elemento.reload.device).to eq(livre)
      expect(antigo.reload).to have_attributes(deviceable_type: nil, deviceable_id: nil)
      expect(antigo.backups.count).to eq(1)
      expect(elemento.enlace_extremidades).to eq([ponta])
    end

    it 'troca por um device novo' do
      expect { atualizar(elemento, device_id: 'novo', novo_device_equipamento_id: equipamento.id) }
        .to change(Devices::Generico, :count).by(1)

      expect(elemento.reload.device).to eq(Devices::Generico.last)
      expect(antigo.reload.deviceable).to be_nil
    end

    it 'desvincula com "Nenhum"' do
      atualizar(elemento, device_id: '')

      expect(elemento.reload.device).to be_nil
      expect(Device).to exist(antigo.id)
    end

    it 'mantém o device quando a escolha não muda ou não é enviada' do
      atualizar(elemento, device_id: antigo.id, nome: 'Switch Beta')
      expect(elemento.reload).to have_attributes(nome: 'Switch Beta', device: antigo)

      atualizar(elemento, nome: 'Switch Gama')
      expect(elemento.reload).to have_attributes(nome: 'Switch Gama', device: antigo)
    end

    it 'não troca o device quando o formulário é inválido' do
      livre = create(:generico_device)

      atualizar(elemento, nome: '', device_id: livre.id)

      expect(response).to have_http_status(422)
      expect(pagina.at_css('.container-fluid.py-3 h2').text).to eq('Editar Switch Alfa')
      expect(selecionado('device_id')).to eq(livre.id.to_s)
      expect(antigo.reload.deviceable).to eq(elemento)
      expect(livre.reload.deviceable).to be_nil
    end

    describe 'com o formulário aberto antes de outra pessoa trocar o device' do
      let(:trocado) { create(:generico_device) }

      def original_no_formulario
        pagina.at_css("[name='elemento_rede[device_id_original]']")['value'].to_s
      end

      def abrir_e_trocar(novo)
        get "/elementos_rede/#{elemento.id}/edit"
        original = original_no_formulario
        ElementoRede.find(elemento.id).update!(device_id: novo&.id)
        original
      end

      it 'mantém a troca quando só o nome mudou' do
        original = abrir_e_trocar(trocado)

        atualizar(elemento, nome: 'Switch Beta', device_id: original, device_id_original: original)

        expect(elemento.reload).to have_attributes(nome: 'Switch Beta', device: trocado)
      end

      it 'mantém o device vinculado a um nó que não tinha nenhum' do
        elemento.update!(device_id: '')
        original = abrir_e_trocar(trocado)
        expect(original).to eq('')

        atualizar(elemento, nome: 'Switch Beta', device_id: '', device_id_original: original)

        expect(elemento.reload).to have_attributes(nome: 'Switch Beta', device: trocado)
      end

      it 'mostra a troca, e não a escolha antiga, se outro campo é inválido' do
        original = abrir_e_trocar(trocado)

        atualizar(elemento, nome: '', device_id: original, device_id_original: original)

        expect([selecionado('device_id'), original_no_formulario]).to eq([trocado.id.to_s] * 2)
      end

      it 'recusa outra escolha até ela ser confirmada', :aggregate_failures do
        outro = create(:generico_device)
        original = abrir_e_trocar(trocado)

        atualizar(elemento, device_id: outro.id, device_id_original: original)

        expect(response).to have_http_status(422)
        expect(pagina.text).to include('Dispositivo foi trocado por outra pessoa')
        expect(elemento.reload.device).to eq(trocado)
        expect(selecionado('device_id')).to eq(outro.id.to_s)

        atualizar(elemento, device_id: outro.id, device_id_original: original_no_formulario)
        expect(elemento.reload.device).to eq(outro)
      end
    end

    describe 'com um device antigo de MAC repetido' do
      let(:repetido) { build(:generico_device, mac: antigo.mac).tap { |device| device.save!(validate: false) } }

      it 'explica por que não pode ser desvinculado, mas deixa editar o resto', :aggregate_failures do
        repetido

        atualizar(elemento, device_id: '')
        expect(response).to have_http_status(422)
        expect(pagina.text).to include('Dispositivo não pode ser trocado', 'já está em uso')

        atualizar(elemento, device_id: antigo.id, nome: 'Switch Beta')
        expect(elemento.reload).to have_attributes(nome: 'Switch Beta', device: antigo)
      end

      it 'explica por que não pode ser vinculado' do
        expect { criar(type: 'Olt', nome: 'OLT Beta', device_id: repetido.id) }.not_to change(Olt, :count)

        expect(pagina.text).to include('Dispositivo não pode ser trocado', 'já está em uso')
      end
    end

    it 'volta a mostrar o device atual quando o escolhido é recusado', :aggregate_failures do
      ocupado = create(:generico_device, deviceable: create(:olt))

      atualizar(elemento, device_id: ocupado.id, device_id_original: antigo.id)
      expect(pagina.text).to include('Dispositivo não está disponível')
      expect(selecionado('device_id')).to eq(antigo.id.to_s)

      atualizar(elemento, device_id: selecionado('device_id').to_s, device_id_original: antigo.id)
      expect(elemento.reload.device).to eq(antigo)
    end

    it 'não muda o tipo' do
      atualizar(elemento, type: 'Olt', nome: 'Switch Beta')

      expect(ElementoRede.find(elemento.id)).to be_a(Switch).and have_attributes(nome: 'Switch Beta')
    end
  end

  describe 'GET /elementos_rede/:id' do
    it 'mostra o nó e o device, sem as credenciais', :aggregate_failures do
      elemento = create(:radio, nome: 'Rádio Alfa', ip: '192.0.2.60', observacoes: 'No topo da torre')
      device = create(:ubiquiti_device, deviceable: elemento, equipamento: equipamento, mac: '02:00:00:00:00:01',
                                        usuario: 'usuario-exemplo', senha: 'senha-exemplo',
                                        last_seen_at: Time.current)
      DeviceBackup.store(device, 'config')

      get "/elementos_rede/#{elemento.id}"

      expect(pagina.text).to include('Rádio Alfa', '192.0.2.60', 'Fabricante Exemplo SW-24', '02:00:00:00:00:01',
                                     'No topo da torre')
      expect(pagina.at_css("a[href='#{device_backups_path(device)}']").text).to eq('Ver backups (1)')
      expect(response.body).not_to include('usuario-exemplo')
      expect(response.body).not_to include('senha-exemplo')
    end

    it 'mostra uma OLT sem IP e sem device' do
      get "/elementos_rede/#{create(:olt).id}"

      expect(pagina.text).to include('Sem IP', 'Nenhum dispositivo vinculado')
    end
  end

  describe 'DELETE /elementos_rede/:id' do
    let!(:elemento) { create(:switch) }

    it 'exclui e mantém o device' do
      device = create(:generico_device, deviceable: elemento)

      delete "/elementos_rede/#{elemento.id}"

      expect(response).to redirect_to('/elementos_rede')
      expect(flash[:notice]).to eq('Elemento de rede removido com sucesso.')
      expect(device.reload.deviceable_id).to be_nil
    end

    it 'mostra o motivo quando há enlaces' do
      ponta = create(:enlace).ponta_a
      ponta.infraestrutura = elemento
      ponta.save!(validate: false)

      delete "/elementos_rede/#{elemento.id}"
      follow_redirect!

      expect(pagina.at_css('.alert-danger').text).to include('existem enlaces dependentes')
      expect(ElementoRede).to exist(elemento.id)
    end
  end

  # Os devices genéricos livres também aparecem nos formulários de ponto e de enlace
  describe 'device genérico livre em outras páginas' do
    let!(:livre) { create(:generico_device, equipamento: equipamento) }

    it 'pode ser escolhido em um ponto', :aggregate_failures do
      ponto = create(:ponto, :radio, ip: '192.0.2.80')

      get "/pontos/#{ponto.id}/edit"
      expect(response.body).to include("Device ##{livre.id} · SW-24")

      patch "/pontos/#{ponto.id}", params: { ponto: { device_id: livre.id } }
      expect(livre.reload.deviceable).to eq(ponto)

      ["/pontos/#{ponto.id}", "/pontos/#{ponto.id}/edit", '/pontos'].each do |caminho|
        get caminho
        expect(response).to have_http_status(:ok)
      end
    end

    it 'não pode ser tomado de um elemento de rede por um ponto', :aggregate_failures do
      elemento = create(:switch)
      livre.update!(deviceable: elemento)
      ponto = create(:ponto, :radio, nome: 'Setor Alfa', ip: '192.0.2.80')
      atual = create(:ubiquiti_device, deviceable: ponto)

      patch "/pontos/#{ponto.id}", params: { ponto: { nome: 'Setor Beta', device_id: livre.id } }

      expect(response).to have_http_status(422)
      expect(pagina.text).to include('Dispositivo não está disponível: pertence a um elemento de rede')
      expect(livre.reload.deviceable).to eq(elemento)
      expect(ponto.reload).to have_attributes(nome: 'Setor Alfa', device: atual)
      expect(pagina.at_css("[name='ponto[device_id]'] option[selected]")&.[]('value')).to eq(atual.id.to_s)
    end

    it 'pode ser escolhido em uma ponta de enlace', :aggregate_failures do
      enlace = create(:enlace)

      get "/enlaces/#{enlace.id}/edit"
      expect(response.body).to include("Device ##{livre.id} · SW-24")

      patch "/enlaces/#{enlace.id}", params: {
        enlace: { extremidades_attributes: { '0' => { id: enlace.ponta_a.id, device_id: livre.id } } }
      }
      expect(livre.reload.deviceable).to eq(enlace.ponta_a)

      ["/enlaces/#{enlace.id}", "/enlaces/#{enlace.id}/edit", '/enlaces'].each do |caminho|
        get caminho
        expect(response).to have_http_status(:ok)
      end
    end
  end
end
