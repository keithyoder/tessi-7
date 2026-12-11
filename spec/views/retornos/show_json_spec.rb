# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'retornos/show.json.jbuilder' do
  let(:retorno) { create(:retorno) }
  let(:json) { JSON.parse(rendered) }

  before do
    assign(:retorno, retorno)
    render template: 'retornos/show', formats: :json
  end

  it 'inclui os dados do retorno' do
    expect(json).to include('id' => retorno.id, 'pagamento_perfil_id' => retorno.pagamento_perfil_id)
  end

  it 'não expõe o perfil de pagamento' do
    expect(json.keys).not_to include('pagamento_perfil', 'client_id', 'client_secret')
  end
end
