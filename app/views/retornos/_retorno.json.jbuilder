# frozen_string_literal: true

# Somente o id do perfil: o registro completo contém as credenciais do banco.
json.extract! retorno, :id, :pagamento_perfil_id, :data, :sequencia, :created_at, :updated_at
json.url retorno_url(retorno, format: :json)
