# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Ponto do
  context 'quando criado pela factory' do
    it 'cria um ponto de fibra válido com a trait :fibra' do
      ponto = create(:ponto, :fibra).reload

      expect(ponto).to have_attributes(tecnologia: 'Fibra', sistema: 'Mikrotik', equipamento: nil)
    end

    it 'cria um ponto de rádio válido com a trait :radio' do
      ponto = create(:ponto, :radio).reload

      expect(ponto).to have_attributes(tecnologia: 'Radio', sistema: 'Ubnt', equipamento: 'NanoStation loco M5')
    end
  end
end
