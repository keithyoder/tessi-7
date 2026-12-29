# frozen_string_literal: true

# Nós da rede que não são Servidor nem Ponto: switches, OLTs, roteadores e
# rádios. Nenhuma coluna guarda segredo: o ERP não armazena senhas SNMP.
class CriarElementosRede < ActiveRecord::Migration[7.2]
  def change
    create_table :elementos_rede do |t|
      t.string :type, null: false
      t.string :nome, null: false
      t.inet :ip
      t.inet :ipv6
      t.boolean :ativo, null: false, default: true
      t.boolean :gerenciavel, null: false, default: true
      t.text :observacoes
      t.string :snmp_versao
      t.integer :snmp_porta

      t.timestamps
    end
  end
end
