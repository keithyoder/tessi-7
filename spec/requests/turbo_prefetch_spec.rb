# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Prefetch do Turbo', type: :request do
  include Devise::Test::IntegrationHelpers

  before { sign_in create(:user, :admin) }

  # O Turbo 8 busca o destino de um link quando o mouse passa sobre ele, e há
  # links GET que alteram dados (estornar e cancelar fatura, por exemplo).
  it 'fica desligado no layout' do
    get enlaces_path

    meta = response.parsed_body.at_css('head meta[name="turbo-prefetch"]')
    expect(meta&.[]('content')).to eq('false')
  end
end
