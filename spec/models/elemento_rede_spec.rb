# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ElementoRede do
  describe 'tipos' do
    { Switch => 'Switch', Olt => 'Olt', Roteador => 'Roteador', Radio => 'Radio' }.each do |classe, tipo|
      it "grava e lê #{tipo} na tabela elementos_rede" do
        elemento = classe.create!(nome: 'Nó Alfa')

        lido = described_class.find(elemento.id)
        expect(lido).to be_a(classe)
        expect(lido).to have_attributes(type: tipo, ativo: true, gerenciavel: true, ip: nil, to_s: 'Nó Alfa')
      end
    end

    it 'não aceita um elemento sem tipo' do
      elemento = described_class.new(nome: 'Nó Alfa')

      expect(elemento).not_to be_valid
      expect(elemento.errors).to include(:type)
    end
  end

  it 'exige o nome' do
    expect(build(:switch, nome: '')).not_to be_valid
  end

  it 'aceita um switch não gerenciável sem ip' do
    expect(create(:switch, :nao_gerenciavel).reload).to have_attributes(gerenciavel: false, ip: nil)
  end

  it 'grava ipv4 e ipv6' do
    elemento = create(:roteador, ip: '192.0.2.60', ipv6: '2001:db8::60').reload

    expect(elemento).to have_attributes(ip: IPAddr.new('192.0.2.60'), ipv6: IPAddr.new('2001:db8::60'))
  end

  it 'recusa um endereço inválido, da outra família ou com máscara, em vez de perdê-lo' do
    %w[192.0.2.300 abc 2001:db8::1 192.0.2.5/24].each { |ip| expect(build(:olt, ip: ip)).not_to be_valid }
    %w[2001:db8::g 192.0.2.5 2001:db8::5/64].each { |ip| expect(build(:olt, ipv6: ip)).not_to be_valid }
    expect(described_class.find(create(:olt, ip: '192.0.2.5', ipv6: '2001:db8::5').id)).to be_valid
  end

  it 'ignora espaços em volta do endereço' do
    expect(build(:olt, ip: ' 192.0.2.5 ', ipv6: " 2001:db8::5\n")).to be_valid.and have_attributes(
      ip: IPAddr.new('192.0.2.5'), ipv6: IPAddr.new('2001:db8::5')
    )
  end

  it 'usa as rotas e os parâmetros de ElementoRede em todos os tipos' do
    expect([Switch, Olt, Roteador, Radio].map(&:model_name).uniq).to eq([described_class.model_name])
    expect(described_class.model_name).to have_attributes(param_key: 'elemento_rede', route_key: 'elementos_rede')
  end

  describe 'SNMP' do
    it 'aceita as versões 1, 2c e 3 e grava em branco como NULL' do
      expect(%w[1 2c 3].map { |versao| build(:switch, snmp_versao: versao) }).to all(be_valid)
      expect(create(:switch, snmp_versao: '').snmp_versao).to be_nil
      expect(build(:switch, snmp_versao: '4')).not_to be_valid
    end

    it 'só aceita uma porta válida' do
      expect(build(:switch, snmp_porta: 161)).to be_valid
      expect(build(:switch, snmp_porta: 0)).not_to be_valid
      expect(build(:switch, snmp_porta: 65_536)).not_to be_valid
    end

    it 'não tem coluna para segredos' do
      expect(described_class.column_names).to match_array(
        %w[id type nome ip ipv6 ativo gerenciavel observacoes snmp_versao snmp_porta created_at updated_at]
      )
    end
  end

  it 'não expõe as observações à busca' do
    expect(described_class.ransackable_attributes).to match_array(%w[nome type ativo gerenciavel ip_string ipv6_string])
  end

  describe 'device' do
    let(:elemento) { create(:switch) }

    it 'pode não ter device' do
      expect(elemento.device).to be_nil
    end

    it 'tem no máximo um' do
      create(:generico_device, deviceable: elemento)

      expect { create(:generico_device, deviceable: elemento) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  # Uma corrida real precisaria de duas conexões sem a transação da spec; aqui
  # se verifica que os locks são pedidos, e na ordem certa
  describe 'locks' do
    def locks_e_vinculos(&)
      consultas = []
      registrar = ->(*, dados) { consultas << dados[:sql] if dados[:sql].match?(/FOR UPDATE|UPDATE "devices"/) }
      ActiveSupport::Notifications.subscribed(registrar, 'sql.active_record', &)
      consultas.map { |sql| "#{sql.end_with?('FOR UPDATE') ? 'lock' : 'update'} #{sql[/(devices|elementos_rede)/]}" }
    end

    let!(:elemento) { described_class.find(create(:switch).id) }
    let!(:device) { create(:generico_device) }

    it 'bloqueia o nó e o device escolhido antes de vinculá-lo' do
      expect(locks_e_vinculos { elemento.update!(device_id: device.id) })
        .to eq(['lock elementos_rede', 'lock devices', 'update devices'])
    end

    it 'bloqueia o nó antes de desvincular o device na exclusão' do
      device.update!(deviceable: elemento)

      expect(locks_e_vinculos { elemento.destroy! }).to eq(['lock elementos_rede', 'update devices'])
    end

    it 'não vincula um device a um nó já excluído' do
      described_class.where(id: elemento.id).delete_all

      expect(elemento.update(device_id: device.id)).to be(false)
      expect(elemento.errors.full_messages).to eq(['Este elemento foi excluído por outra pessoa.'])
      expect(device.reload.deviceable_id).to be_nil
    end
  end

  describe '#destroy' do
    let(:elemento) { create(:radio) }
    let(:device) { create(:ubiquiti_device, deviceable: elemento) }

    # As extremidades ainda não aceitam ElementoRede, por isso pula a validação
    def ligar_ponta_a(**infraestrutura)
      ponta = create(:enlace).ponta_a
      ponta.assign_attributes(infraestrutura)
      ponta.save!(validate: false)
    end

    before { DeviceBackup.store(device, 'config') }

    it 'desvincula o device e mantém seus backups' do
      expect(elemento.reload.destroy).to be_truthy

      expect(device.reload).to have_attributes(deviceable_type: nil, deviceable_id: nil)
      expect(device.backups.count).to eq(1)
    end

    it 'não exclui um elemento com enlaces, nem desvincula o device' do
      ligar_ponta_a(infraestrutura_type: 'ElementoRede', infraestrutura_id: elemento.id)

      expect(elemento.reload.destroy).to be(false)

      expect(elemento.errors.full_messages).to eq(
        ['Não é possível excluir o registro pois existem enlaces dependentes']
      )
      expect(described_class).to exist(elemento.id)
      expect(device.reload.deviceable).to eq(elemento)
    end

    it 'ignora o enlace de outro tipo de nó com o mesmo id' do
      ligar_ponta_a(infraestrutura_type: 'Servidor', infraestrutura_id: elemento.id)

      expect(elemento.reload.destroy).to be_truthy
    end
  end
end
