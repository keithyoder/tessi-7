# frozen_string_literal: true

# Guarda a fatura pela qual o cliente liberou a própria conexão.
# O índice único garante uma liberação por fatura.
class AdicionarFaturaAExcecoes < ActiveRecord::Migration[7.2]
  def change
    add_reference :excecoes, :fatura, null: true, index: { unique: true }, foreign_key: { on_delete: :nullify }
  end
end
