# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'devices:backup' do # rubocop:disable RSpec/DescribeClass
  let(:servico) { instance_double(Devices::Ubiquiti::BackupService) }
  let(:tarefa) do
    aplicacao = Rake::Application.new
    Rake.with_application(aplicacao) do
      Rake::Task.define_task(:environment)
      load Rails.root.join('lib/tasks/devices.rake')
    end
    aplicacao['devices:backup']
  end

  before do
    allow(Devices::Ubiquiti::BackupService).to receive(:new).and_return(servico)
    allow(servico).to receive(:call).and_return(success: true, backup: instance_double(DeviceBackup, id: 7), skipped: false)
  end

  it 'faz backup do device de um ElementoRede' do
    device = create(:ubiquiti_device, deviceable: create(:radio, nome: 'Rádio Alfa'))

    expect { tarefa.invoke }.to output(/Rádio Alfa\s+salvo \(backup #7\)/).to_stdout
    expect(Devices::Ubiquiti::BackupService).to have_received(:new).with(device)
  end

  it 'ignora um ElementoRede sem ip, sem tentar conexão nem falhar' do
    create(:ubiquiti_device, deviceable: create(:radio, nome: 'Rádio Alfa', ip: nil))

    expect { tarefa.invoke }.to output(/Rádio Alfa\s+ignorado \(sem IP\).*Ignorados: 1.*Falhas:   0/m).to_stdout
    expect(Devices::Ubiquiti::BackupService).not_to have_received(:new)
  end

  it 'continua tentando o backup de outro dono sem ip' do
    device = create(:ubiquiti_device, deviceable: create(:enlace).ponta_a)

    expect(device.ip).to eq('')
    expect { tarefa.invoke }.to output(/Enlace: .*salvo/).to_stdout
    expect(Devices::Ubiquiti::BackupService).to have_received(:new).with(device)
  end

  it 'não tenta backup de um device genérico' do
    create(:generico_device, deviceable: create(:switch))

    expect { tarefa.invoke }.to output(/backup de 0 device/).to_stdout
  end

  it 'lista a falha de um ElementoRede e termina com erro' do
    create(:ubiquiti_device, deviceable: create(:radio, nome: 'Rádio Alfa', ip: '192.0.2.70'))
    allow(servico).to receive(:call).and_return(success: false, error: 'tempo esgotado')

    expect { expect { tarefa.invoke }.to raise_error(SystemExit) }.to output(/- Rádio Alfa \(192\.0\.2\.70\)/).to_stdout
  end
end
