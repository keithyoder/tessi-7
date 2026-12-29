# frozen_string_literal: true

# Páginas públicas mostradas ao cliente. A conexão é identificada somente pelo
# endereço de origem da requisição (REMOTE_ADDR); nenhum parâmetro escolhe
# cliente, contrato ou fatura.
class SacController < ApplicationController
  layout 'sac'

  skip_before_action :authenticate_user!
  skip_authorization_check
  # Somente `entrada`, que não altera nada: `liberar` precisa continuar protegida
  skip_forgery_protection only: :entrada
  before_action :nao_armazenar_nem_indexar
  before_action :set_situacao, except: :entrada

  # Página expirada ou pedido forjado: volta à página, sem liberar
  rescue_from ActionController::InvalidAuthenticityToken do
    nao_armazenar_nem_indexar
    redirect_to sac_path(expirou: 1, anchor: 'liberar'), status: :see_other
  end

  # Quem pede outro formato (aplicativos, por exemplo) recebe 406, sem erro no log
  rescue_from ActionController::UnknownFormat do
    head :not_acceptable
  end

  # O roteador pode mandar o cliente para cá com POST. Não usa os parâmetros nem altera nada.
  # `head` com endereço relativo, e não `redirect_to`: com `assume_ssl`, este sempre mandaria
  # para https, e o cliente suspenso que chegou por http pode não conseguir abrir.
  def entrada
    head :see_other, location: sac_path
  end

  def inadimplencia
    @vencimento = primeira_fatura_vencida
    @suspensao = @vencimento + 15.days if @vencimento
  end

  def suspensao
    @confirmando = params[:confirmar].present? && @situacao.pode_liberar?
    @expirou = params[:expirou].present?
  end

  def liberar
    Sac::LiberarService.call(@conexao)
    redirect_to sac_path, status: :see_other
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

  def set_situacao
    @conexao = Conexoes::IdentificarPorEnderecoService.call(request.remote_addr)
    @situacao = Sac::Situacao.new(@conexao)
  end
end
