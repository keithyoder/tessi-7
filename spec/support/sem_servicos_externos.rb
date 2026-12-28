# frozen_string_literal: true

# Trava de segurança: nenhuma spec pode chegar a um roteador ou à Efí.
# Não herda de StandardError para não ser engolida pelos `rescue` da aplicação.
class ServicoExternoNaSpec < Exception; end # rubocop:disable Lint/InheritException

RSpec.configure do |config|
  config.before do
    allow(MTik).to receive(:command).and_raise(ServicoExternoNaSpec, 'roteador real chamado em spec')
    allow(SdkRubyApisEfi).to receive(:new).and_raise(ServicoExternoNaSpec, 'API da Efí chamada em spec')
  end
end
