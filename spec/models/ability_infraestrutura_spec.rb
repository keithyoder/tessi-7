# frozen_string_literal: true

require 'rails_helper'

# Matriz esperada: cargo => modelo => ações permitidas
module MatrizDePermissoes
  ACOES = %i[index show new create edit update destroy backup backups mapa snmp manage].freeze
  LEITURA = %i[index show].freeze
  EDICAO = %i[edit update].freeze
  CADASTRO = %i[new create edit update].freeze
  LEITURA_SERVIDOR = (LEITURA + %i[mapa]).freeze
  MODELOS = [Servidor, Ponto, Enlace, FibraRede, FibraCaixa, ElementoRede].freeze

  SEM_ACESSO = MODELOS.index_with { [] }.freeze
  ATENDENTE = MODELOS.index_with { LEITURA }.merge(Servidor => LEITURA_SERVIDOR).freeze

  CARGOS = {
    nil => SEM_ACESSO,
    'tecnico_campo' => SEM_ACESSO,
    'admin' => MODELOS.index_with { ACOES },
    'tecnico_n1' => ATENDENTE.merge(FibraCaixa => LEITURA + EDICAO),
    'tecnico_n2' => ATENDENTE.merge(
      Servidor => LEITURA_SERVIDOR + EDICAO + %i[backup backups],
      Ponto => LEITURA + EDICAO,
      Enlace => LEITURA + CADASTRO,
      FibraRede => LEITURA + CADASTRO,
      FibraCaixa => LEITURA + CADASTRO,
      ElementoRede => ACOES
    ),
    'financeiro_n1' => ATENDENTE,
    'financeiro_n2' => ATENDENTE
  }.freeze
end

# Caracterização das permissões de cada cargo sobre a infraestrutura de rede
RSpec.describe Ability do
  it 'cobre todos os cargos existentes' do
    expect(MatrizDePermissoes::CARGOS.keys.compact).to match_array(User.roles.keys)
  end

  MatrizDePermissoes::CARGOS.each do |cargo, permissoes|
    context "com o cargo #{cargo || 'nenhum'}" do
      let(:ability) { described_class.new(build(:user, role: cargo)) }

      permissoes.each do |modelo, permitidas|
        it "permite em #{modelo.name} somente: #{permitidas.join(', ').presence || 'nada'}" do
          concedidas = MatrizDePermissoes::ACOES.select { |acao| ability.can?(acao, modelo) }

          expect(concedidas).to match_array(permitidas)
        end
      end
    end
  end

  context 'sem usuário' do
    it 'não permite nada' do
      ability = described_class.new(nil)

      concedidas = MatrizDePermissoes::MODELOS.product(MatrizDePermissoes::ACOES).select { |modelo, acao| ability.can?(acao, modelo) }

      expect(concedidas).to be_empty
    end
  end
end
