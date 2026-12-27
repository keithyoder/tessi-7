# frozen_string_literal: true

class IpRedesController < ApplicationController
  load_and_authorize_resource

  # GET /ip_redes
  def index
    @search_params = params.fetch(:q, {}).permit(:ponto_nome_or_rede_string_cont, :ponto_id_eq, :familia_eq).to_h
    @q = IpRede.accessible_by(current_ability).ransack(params[:q])

    @pagy, @ip_redes = pagy(@q.result.includes(:ponto).order(:rede).with_ocupados_count, limit: 12)
  end

  # GET /ip_redes/1
  def show
    @ip_rede = IpRede.find(params[:id])
    @conexoes = @ip_rede.conexoes
      .includes(:pessoa, :plano)
      .order(@ip_rede.ipv6? ? :ipv6 : :ip)
  end

  # GET /ip_redes/new
  def new
    @ip_rede.ponto_id = params[:ponto_id]
  end

  # GET /ip_redes/1/edit
  def edit; end

  # POST /ip_redes
  def create
    if @ip_rede.save
      redirect_to @ip_rede, notice: t('.notice')
    else
      render :new, status: :unprocessable_content
    end
  end

  # PATCH/PUT /ip_redes/1
  def update
    if @ip_rede.update(ip_rede_params)
      redirect_to @ip_rede, notice: t('.notice')
    else
      render :edit, status: :unprocessable_content
    end
  end

  # DELETE /ip_redes/1
  def destroy
    @ip_rede.destroy
    redirect_to ip_redes_url, notice: t('.notice')
  end

  private

  def ip_rede_params
    params.require(:ip_rede).permit(:rede, :ponto_id, :subnet)
  end
end
