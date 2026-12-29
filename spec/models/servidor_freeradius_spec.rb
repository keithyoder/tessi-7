# frozen_string_literal: true

require 'rails_helper'

# O FreeRADIUS lê views sobre `servidores` que não estão no db/schema.rb; estas colunas não podem ser
# renomeadas, removidas nem mudar de tipo sem revisar essas views
RSpec.describe Servidor do
  context 'com as colunas usadas pelo FreeRADIUS' do
    let(:colunas) { described_class.connection.columns('servidores').to_h { |c| [c.name, c.type] } }

    it 'usa a tabela servidores' do
      expect(described_class.table_name).to eq('servidores')
    end

    {
      'ip' => :inet,
      'nome' => :string,
      'radius_porta' => :integer,
      'radius_secret' => :string,
      'ativo' => :boolean
    }.each do |coluna, tipo|
      it "tem a coluna #{coluna} do tipo #{tipo}" do
        expect(colunas).to include(coluna => tipo)
      end
    end
  end
end
