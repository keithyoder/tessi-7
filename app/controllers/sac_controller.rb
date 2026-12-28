# frozen_string_literal: true

# Páginas públicas mostradas ao cliente. A conexão é identificada somente pelo
# endereço de origem da requisição (REMOTE_ADDR).
class SacController < ApplicationController
  layout 'sac'

  skip_before_action :authenticate_user!
  skip_authorization_check
  before_action :nao_armazenar_nem_indexar
  before_action :set_conexao

  def inadimplencia
    @vencimento = primeira_fatura_vencida
    @suspensao = @vencimento + 15.days if @vencimento
  end

  def suspensao
    @vencimento = primeira_fatura_vencida
  end

  private

  def primeira_fatura_vencida
    contrato = @conexao&.contrato
    # Não mostra dados de um contrato que está no nome de outra pessoa
    return unless contrato && contrato.pessoa_id == @conexao.pessoa_id

    contrato.faturas.vencidas.first&.vencimento
  end

  def nao_armazenar_nem_indexar
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-Robots-Tag'] = 'noindex, nofollow'
  end

  def set_conexao
    @conexao = Conexoes::IdentificarPorEnderecoService.call(request.remote_addr)
    @primeiro_nome = @conexao&.pessoa&.nome.to_s[/[^[:space:]]+/]
  end
end
