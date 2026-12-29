# frozen_string_literal: true

module SigiloHelper
  MASCARA = '••••••••'

  # Mostra senhas e afins somente a quem pode editar o registro
  def valor_sigiloso(valor, registro)
    return MASCARA unless can?(:update, registro)

    valor.presence || '—'
  end
end
