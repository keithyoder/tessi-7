# frozen_string_literal: true

# Trava de segurança: nenhuma spec pode chegar a um roteador ou à Efí.
# Não herda de StandardError para não ser engolida pelos `rescue` da aplicação.
class ServicoExternoNaSpec < Exception; end # rubocop:disable Lint/InheritException

RSpec.configure do |config|
  # O .env da máquina é carregado nos testes: credenciais de rede dele não podem
  # mudar o resultado das specs
  config.around do |exemplo|
    variaveis = %w[MIKROTIK_USUARIO MIKROTIK_SENHA]
    anteriores = variaveis.index_with { |nome| ENV.delete(nome) }
    exemplo.run
  ensure
    anteriores.each { |nome, valor| ENV[nome] = valor }
  end

  config.before do
    allow(MTik).to receive(:command).and_raise(ServicoExternoNaSpec, 'roteador real chamado em spec')
    allow(SdkRubyApisEfi).to receive(:new).and_raise(ServicoExternoNaSpec, 'API da Efí chamada em spec')
  end
end
