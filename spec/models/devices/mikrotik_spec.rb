# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Devices::Mikrotik do
  let(:servidor) { create(:servidor, ip: '192.0.2.1') }
  let(:visto_em) { Time.zone.local(2026, 1, 10, 12) }
  let!(:device) do
    described_class.create!(
      deviceable: servidor, last_seen_at: visto_em, firmware: '7.10', board_name: 'RB-Antigo',
      serial_number: 'SERIE1', uptime: '1d', cpu_load: 7, ppp_users_count: 40, hotspot_users_count: 12
    )
  end

  let(:respostas) do
    {
      '/system/resource/print' => [[{ 'uptime' => '2d', 'version' => '7.16', 'cpu-load' => '15',
                                      'board-name' => 'RB-Novo' }]],
      '/system/routerboard/print' => [[{ 'model' => 'RB-Novo', 'serial-number' => 'SERIE1' }]],
      '/ppp/active/print' => [[{ '!re' => nil, '.id' => '*1' }, { '!re' => nil, '.id' => '*2' }, { '!done' => nil }]],
      '/ip/hotspot/active/print' => [[{ '!re' => nil, '.id' => '*1' }, { '!done' => nil }]]
    }
  end

  # Consultas ausentes do hash falham como um roteador fora do ar
  def simular_roteador(respostas)
    allow(MTik).to receive(:command) do |argumentos|
      respostas.fetch(argumentos[:command]) { raise Errno::ETIMEDOUT }
    end
  end

  shared_examples 'device não atualizado' do
    it 'retorna false e preserva todas as leituras' do
      expect { expect(device.atualizar!).to be(false) }.not_to(change { device.reload.attributes })
    end

    it 'faz o job marcar o servidor como fora do ar' do
      servidor.update!(ativo: true, up: true)

      MonitorarServidoresJob.perform_now

      expect(servidor.reload.up).to be(false)
      expect(device.reload.last_seen_at).to eq(visto_em)
    end
  end

  describe '#atualizar!' do
    context 'quando o roteador responde' do
      before { simular_roteador(respostas) }

      it 'grava as leituras e o horário da resposta' do
        freeze_time do
          expect(device.atualizar!).to be(true)
          expect(device.reload).to have_attributes(
            last_seen_at: Time.current, firmware: '7.16', board_name: 'RB-Novo', uptime: '2d',
            cpu_load: 15, ppp_users_count: 2, hotspot_users_count: 1
          )
        end
      end

      it 'faz o job marcar o servidor como no ar' do
        servidor.update!(ativo: true, up: false)

        MonitorarServidoresJob.perform_now

        expect(servidor.reload.up).to be(true)
      end

      it 'limita a espera pela conexão' do
        device.atualizar!

        expect(MTik).to have_received(:command).with(hash_including(conn_timeout: 5)).at_least(:once)
      end

      it 'retira o limite de respostas somente das contagens de usuários' do
        limites = {}
        allow(MTik).to receive(:command) do |argumentos|
          limites[argumentos[:command]] = argumentos.fetch(:limit, :padrao)
          respostas.fetch(argumentos[:command])
        end

        device.atualizar!

        expect(limites).to eq(
          '/system/resource/print' => :padrao, '/system/routerboard/print' => :padrao,
          '/ppp/active/print' => 0, '/ip/hotspot/active/print' => 0
        )
      end
    end

    context 'quando o roteador não responde' do
      before { simular_roteador({}) }

      it_behaves_like 'device não atualizado'
    end

    context 'quando o roteador recusa as consultas' do
      before do
        recusa = [[{ '!trap' => nil, 'message' => 'not enough permissions' }, { '!done' => nil }]]
        simular_roteador(respostas.transform_values { recusa })
      end

      it_behaves_like 'device não atualizado'
    end

    context 'quando o servidor não tem credenciais' do
      let(:servidor) { create(:servidor, ip: '192.0.2.1', usuario: nil, senha: nil) }

      it_behaves_like 'device não atualizado'
    end

    context 'quando só a contagem de usuários falha' do
      before { simular_roteador(respostas.slice('/system/resource/print', '/system/routerboard/print')) }

      it 'mantém as contagens anteriores em vez de gravar zero' do
        expect(device.atualizar!).to be(true)
        expect(device.reload).to have_attributes(firmware: '7.16', ppp_users_count: 40, hotspot_users_count: 12)
      end
    end

    context 'quando o roteador recusa só a contagem de usuários' do
      before do
        recusa = [[{ '!trap' => nil, 'message' => 'not enough permissions' }, { '!done' => nil }]]
        simular_roteador(respostas.merge('/ppp/active/print' => recusa, '/ip/hotspot/active/print' => recusa))
      end

      it 'mantém as contagens anteriores' do
        expect(device.atualizar!).to be(true)
        expect(device.reload).to have_attributes(firmware: '7.16', ppp_users_count: 40, hotspot_users_count: 12)
      end
    end

    context 'quando não há usuários conectados' do
      before do
        vazio = [[{ '!done' => nil }]]
        simular_roteador(respostas.merge('/ppp/active/print' => vazio, '/ip/hotspot/active/print' => vazio))
      end

      it 'grava zero' do
        device.atualizar!

        expect(device.reload).to have_attributes(ppp_users_count: 0, hotspot_users_count: 0)
      end
    end

    context 'quando a resposta vem sem o uso de CPU' do
      before do
        simular_roteador(respostas.merge('/system/resource/print' => [[{ 'version' => '7.16' }]]))
      end

      it 'mantém o uso de CPU anterior' do
        device.atualizar!

        expect(device.reload).to have_attributes(firmware: '7.16', cpu_load: 7)
      end
    end

    context 'quando só a consulta da placa responde' do
      before { simular_roteador(respostas.slice('/system/routerboard/print')) }

      it 'registra que o roteador foi visto e mantém as demais leituras' do
        expect(device.atualizar!).to be(true)
        expect(device.reload.last_seen_at).to be > visto_em
        expect(device).to have_attributes(firmware: '7.10', cpu_load: 7)
      end
    end
  end
end
