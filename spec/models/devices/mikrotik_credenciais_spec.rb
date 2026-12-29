# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Devices::Mikrotik do
  def device_de(dono, **atributos)
    described_class.find(create(:mikrotik_device, deviceable: dono, **atributos).id)
  end

  it 'usa as credenciais do Servidor dono' do
    device = device_de(create(:servidor, usuario: 'operador', senha: 'segredo'))

    expect(device).to have_attributes(effective_user: 'operador', effective_password: 'segredo')
  end

  it 'não tem credenciais padrão sem dono' do
    expect(device_de(nil)).to have_attributes(effective_user: nil, effective_password: nil)
  end

  context 'com um ElementoRede como dono' do
    let(:roteador) { create(:roteador) }

    it 'não tem credenciais padrão e não se conecta' do
      device = device_de(roteador)

      expect(device).to have_attributes(effective_user: nil, effective_password: nil)
      expect(device.mk_command('/system/resource/print')).to be_nil
      expect(MTik).not_to have_received(:command)
    end

    it 'usa as credenciais do próprio device' do
      device = device_de(roteador, usuario: 'operador', senha: 'segredo')

      expect(device).to have_attributes(effective_user: 'operador', effective_password: 'segredo')
    end
  end
end
