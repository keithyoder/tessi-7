# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SettingsController, type: :controller do
  describe 'POST #create com os mínimos da suspensão' do
    let(:minimos) { { suspensao_minimo_hoje: '15', suspensao_minimo_ontem: '5' } }

    it 'grava quando é administrador' do
      sign_in create(:user, :admin)

      post :create, params: { setting: minimos }

      expect([Setting.suspensao_minimo_hoje, Setting.suspensao_minimo_ontem]).to eq([15, 5])
    end

    it 'ignora para os demais usuários' do
      sign_in create(:user, :financeiro_n2)

      post :create, params: { setting: minimos }

      expect([Setting.suspensao_minimo_hoje, Setting.suspensao_minimo_ontem]).to eq([10, 3])
    end
  end
end
