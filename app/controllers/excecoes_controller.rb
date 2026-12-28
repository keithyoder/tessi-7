# frozen_string_literal: true

class ExcecoesController < ApplicationController
  load_and_authorize_resource
  before_action :set_contratos, only: %i[new edit create update]

  SITUACOES = %w[vigentes expiradas todas].freeze

  # GET /excecoes
  def index
    @situacao = SITUACOES.include?(params[:situacao]) ? params[:situacao] : 'vigentes'

    @q = excecoes_na_situacao.ransack(params[:q])
    # Vigentes: as que vencem primeiro no topo. Demais: as mais recentes.
    @q.sorts = @situacao == 'vigentes' ? 'valido_ate asc' : 'valido_ate desc' if @q.sorts.empty?
    @search_params = @q.conditions.to_h { |c| [c.attributes.first.name, c.values.first.value] }

    @pagy, @excecoes = pagy(@q.result.preload(contrato: :pessoa), limit: 12)
  end

  # GET /excecoes/1
  def show; end

  # GET /excecoes/new
  def new; end

  # GET /excecoes/1/edit
  def edit; end

  # POST /excecoes
  def create
    if @excecao.save
      redirect_to @excecao, notice: t('.notice')
    else
      render :new, status: :unprocessable_content
    end
  end

  # PATCH/PUT /excecoes/1
  def update
    if @excecao.update(excecao_params)
      redirect_to @excecao, notice: t('.notice')
    else
      render :edit, status: :unprocessable_content
    end
  end

  # DELETE /excecoes/1
  def destroy
    @excecao.destroy
    redirect_to excecoes_url, notice: t('.notice'), status: :see_other
  end

  private

  def excecoes_na_situacao
    escopo = Excecao.accessible_by(current_ability)
    @situacao == 'todas' ? escopo : escopo.public_send(@situacao)
  end

  # Contratos ativos, mais o da própria exceção para que a edição não o perca
  def set_contratos
    @contratos = Contrato.ativos.or(Contrato.where(id: @excecao&.contrato_id))
      .eager_load(:pessoa).order('pessoas.nome')
  end

  # Only allow a list of trusted parameters through.
  def excecao_params
    params.require(:excecao).permit(:contrato_id, :valido_ate, :tipo, :usuario)
  end
end
