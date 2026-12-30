# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AcessoMikrotik do
  let(:recusa) { MTik::Error.new('Login failed: invalid user name or password (6)') }
  let(:resposta) { [[{ '!done' => nil }]] }
  let(:tentativas) { [] }

  def usar_ambiente
    ENV['MIKROTIK_USUARIO'] = 'erp_teste'
    ENV['MIKROTIK_SENHA'] = 's3nh@ do:ambiente'
  end

  def responder(recusados: [])
    allow(MTik).to receive(:command) do |argumentos|
      tentativas << argumentos.values_at(:user, :pass)
      raise recusa if recusados.include?(argumentos[:user])

      resposta
    end
  end

  describe 'pelo Servidor' do
    let(:servidor) { create(:servidor, ip: '192.0.2.1', usuario: 'antigo', senha: 'senha_antiga') }

    it 'sem as variáveis, usa o cadastro' do
      responder
      servidor.mk_command('/system/resource/print')

      expect(tentativas).to eq([%w[antigo senha_antiga]])
    end

    it 'com só uma das variáveis, usa o cadastro' do
      ENV['MIKROTIK_USUARIO'] = 'erp_teste'
      responder
      servidor.mk_command('/system/resource/print')

      expect(tentativas).to eq([%w[antigo senha_antiga]])
    end

    it 'com as variáveis, usa o usuário do ERP' do
      usar_ambiente
      responder
      servidor.mk_command('/system/resource/print')

      expect(tentativas).to eq([['erp_teste', 's3nh@ do:ambiente']])
    end

    it 'volta ao cadastro quando o login é recusado, sem gravar senha no log' do
      usar_ambiente
      responder(recusados: ['erp_teste'])
      avisos = []
      allow(Rails.logger).to receive(:warn) { |mensagem| avisos << mensagem }

      expect(servidor.mk_command('/system/resource/print')).to eq(resposta)
      expect(tentativas.map(&:first)).to eq(%w[erp_teste antigo])
      expect(avisos.join).to include('192.0.2.1')
      expect(avisos.join).not_to include('s3nh@', 'senha_antiga')
    end

    it 'propaga a recusa da última credencial' do
      usar_ambiente
      responder(recusados: %w[erp_teste antigo])

      expect { servidor.mk_command('/system/resource/print') }.to raise_error(MTik::Error)
    end

    it 'não tenta de novo quando o roteador está fora do ar' do
      usar_ambiente
      allow(MTik).to receive(:command).and_raise(MTik::Error, 'Login failed: Unable to connect to device.')

      expect { servidor.mk_command('/system/resource/print') }.to raise_error(MTik::Error)
      expect(MTik).to have_received(:command).once
    end

    %i[desconectar_hotspot desconectar_pppoe].each do |metodo|
      it "em #{metodo}, derruba a sessão mesmo com o usuário do ERP recusado" do
        usar_ambiente
        allow(MTik).to receive(:command) do |argumentos|
          tentativas << argumentos.values_at(:user, :command)
          raise recusa if argumentos[:user] == 'erp_teste'

          [[{ '!re' => nil, '.id' => '*1' }]]
        end

        servidor.public_send(metodo, 'cliente_teste')

        do_cadastro = tentativas.filter_map { |user, comando| comando.first.split('/').last if user == 'antigo' }
        expect(do_cadastro).to eq(%w[print remove])
      end
    end

    it 'avisa quando o roteador recusa remover a sessão' do
      allow(MTik).to receive(:command).and_return([[{ '!re' => nil, '.id' => '*1' }]], [[{ '!trap' => nil }]])
      allow(Rails.logger).to receive(:warn)

      servidor.desconectar_pppoe('cliente_teste')

      expect(Rails.logger).to have_received(:warn).with(/permissões/)
    end
  end

  describe 'pelo device' do
    before do
      usar_ambiente
      responder
    end

    def comandar(dono, **atributos)
      device = Devices::Mikrotik.find(create(:mikrotik_device, deviceable: dono, **atributos).id)
      device.mk_command('/system/resource/print')
    end

    it 'usa primeiro as credenciais próprias' do
      comandar(create(:servidor), usuario: 'proprio', senha: 'senha_propria')

      expect(tentativas).to eq([%w[proprio senha_propria]])
    end

    it 'usa o usuário do ERP num elemento de rede' do
      comandar(create(:roteador))

      expect(tentativas.map(&:first)).to eq(['erp_teste'])
    end

    it 'nunca envia o usuário do ERP ao equipamento de um cliente' do
      comandar(create(:conexao, usuario: 'cliente_teste', senha: 'senha_cliente'))

      expect(tentativas).to eq([%w[cliente_teste senha_cliente]])
    end

    it 'não envia o usuário do ERP a um device sem dono' do
      comandar(nil)

      expect(tentativas).to be_empty
    end
  end

  describe 'backup por FTP' do
    let(:servidor) { create(:servidor, nome: 'Roteador Teste', ip: '192.0.2.1', usuario: 'antigo', senha: 'x@y') }
    let(:ftp) { instance_double(Net::FTP, 'passive=': true) }

    before do
      allow(Net::FTP).to receive(:open).and_yield(ftp)
      allow(ftp).to receive(:getbinaryfile).with('Roteador Teste-backup.rsc', nil).and_return('configuracao')
    end

    it 'envia a senha do ambiente sem codificar e anexa o arquivo' do
      usar_ambiente
      allow(ftp).to receive(:login)

      servidor.copiar_backup

      expect(ftp).to have_received(:login).with('erp_teste', 's3nh@ do:ambiente')
      expect(servidor.backup.download).to eq('configuracao')
    end

    it 'volta ao cadastro quando o FTP recusa o usuário do ERP' do
      usar_ambiente
      allow(ftp).to receive(:login) { |usuario, _| raise Net::FTPPermError, '530' if usuario == 'erp_teste' }

      servidor.copiar_backup

      expect(ftp).to have_received(:login).with('antigo', 'x@y')
    end
  end

  it 'não mostra a senha ao inspecionar a credencial' do
    credencial = described_class.credencial('erp_teste', 'segredo', 'ambiente')

    expect("#{credencial} #{credencial.inspect}").not_to include('segredo')
  end
end
