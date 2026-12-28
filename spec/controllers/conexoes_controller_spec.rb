# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConexoesController, type: :controller do
  render_views

  before do
    # Os assets compilados não existem no ambiente de teste
    allow(controller.view_context_class).to receive(:new).and_wrap_original do |original, *args|
      original.call(*args).tap do |view|
        allow(view).to receive_messages(stylesheet_link_tag: '', javascript_include_tag: '')
      end
    end
    sign_in admin_user
  end

  describe 'GET #edit' do
    def ipv6_selecionado(conexao)
      get :edit, params: { id: conexao.id }

      Nokogiri::HTML(response.body).css('select[name="conexao[ipv6]"] option[selected]').pluck('value')
    end

    it 'mantém o prefixo IPv6 selecionado, com a máscara' do
      conexao = create(:conexao, ipv6: '2001:db8:0:100::/56')

      expect(ipv6_selecionado(conexao)).to eq(['2001:db8:0:100::/56'])
    end

    it 'não preenche o IPv6 de quem não tem' do
      expect(ipv6_selecionado(create(:conexao, ipv6: nil)).compact_blank).to be_empty
    end
  end
end
