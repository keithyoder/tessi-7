# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Devices::Mikrotik do
  let(:roteador) { create(:roteador) }

  # Responde como um RouterOS com o número de série dado
  def simular_roteador(serial:)
    allow(MTik).to receive(:command) do |opcoes|
      case opcoes[:command]
      when '/system/resource/print' then [[{ 'version' => '7.0', 'board-name' => 'Placa Exemplo' }]]
      when '/system/routerboard/print' then [[{ 'serial-number' => serial }]]
      else [[{ '.id' => '*1' }, {}]]
      end
    end
  end

  describe '#atualizar!' do
    let(:visto_em) { Time.zone.local(2026, 1, 1, 12) }
    let(:device) do
      create(:mikrotik_device, deviceable: roteador, usuario: 'operador', senha: 'segredo',
                               serial_number: 'SERIE-1', last_seen_at: visto_em)
    end

    it 'registra quando o equipamento respondeu' do
      simular_roteador(serial: 'SERIE-1')

      freeze_time do
        device.atualizar!

        expect(device.reload).to have_attributes(last_seen_at: Time.current, firmware: '7.0')
      end
    end

    it 'mantém last_seen_at quando não há credenciais para conectar' do
      device.update!(usuario: nil, senha: nil)

      device.atualizar!

      expect(device.reload.last_seen_at).to eq(visto_em)
    end

    it 'mantém last_seen_at quando o equipamento não responde' do
      allow(MTik).to receive(:command).and_raise(Errno::EHOSTUNREACH)

      device.atualizar!

      expect(device.reload.last_seen_at).to eq(visto_em)
    end

    context 'quando o número de série muda' do
      before { simular_roteador(serial: 'SERIE-2') }

      it 'cria o device novo com as credenciais próprias do antigo' do
        device.atualizar!

        novo = roteador.reload.device
        expect(novo).not_to eq(device)
        expect(novo).to have_attributes(serial_number: 'SERIE-2', usuario: 'operador', senha: 'segredo', firmware: '7.0')
        expect(device.reload.deviceable).to be_nil
      end

      it 'não copia para o device as credenciais que são do Servidor' do
        servidor = create(:servidor)
        create(:mikrotik_device, deviceable: servidor, serial_number: 'SERIE-1').atualizar!

        expect(servidor.reload.device).to have_attributes(serial_number: 'SERIE-2', usuario: nil, senha: nil)
      end
    end
  end
end
