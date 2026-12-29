# frozen_string_literal: true

class ElementosRedeController < ApplicationController
  authorize_resource
  before_action :set_elemento_rede, only: %i[show edit update destroy]

  def index
    @search_params = params.fetch(:q, {}).permit(:nome_or_ip_string_or_ipv6_string_cont, :type_eq).to_h
    @q = ElementoRede.ransack(@search_params)
    @q.sorts = ['nome', 'id'] if @q.sorts.empty?

    @pagy, @elementos_rede = pagy(@q.result.includes(device: :equipamento))
  end

  def show; end

  def new
    @elemento_rede = ElementoRede.new
  end

  def edit; end

  def create
    # O tipo vem da lista fixa, nunca direto do parâmetro, porque escolhe a classe
    tipo = ElementoRede::TIPOS.find { |nome| nome == params.require(:elemento_rede)[:type] }
    @elemento_rede = ElementoRede.new(type: tipo)
    @elemento_rede.assign_attributes(elemento_rede_params)

    if @elemento_rede.save
      redirect_to @elemento_rede, notice: t('.sucesso')
    else
      render :new, status: :unprocessable_content
    end
  end

  # O tipo não muda na edição: elemento_rede_params não o aceita
  def update
    if @elemento_rede.update(elemento_rede_params)
      redirect_to @elemento_rede, notice: t('.sucesso')
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @elemento_rede.destroy
      redirect_to elementos_rede_url, notice: t('.sucesso')
    else
      # A chave é a classe do alerta no layout
      redirect_to @elemento_rede, flash: { danger: @elemento_rede.errors.full_messages.to_sentence }
    end
  end

  private

  def set_elemento_rede
    @elemento_rede = ElementoRede.find(params[:id])
  end

  def elemento_rede_params
    params.require(:elemento_rede).permit(
      :nome, :ip, :ipv6, :ativo, :gerenciavel, :snmp_versao, :snmp_porta, :observacoes,
      :device_id, :device_id_original, :novo_device_equipamento_id, :novo_device_mac
    )
  end
end
