# frozen_string_literal: true

class ServidoresController < ApplicationController
  # O JSON do mapa vai para o HTML da página: sem as senhas da conexão e do ponto
  MAPA_JSON = {
    except: :senha,
    include: [:pessoa, :logradouro, :bairro, :logradouro_pessoa, { ponto: { only: %i[id nome] } }]
  }.freeze

  before_action :set_servidor, only: %i[show edit update destroy backup mapa]
  authorize_resource

  # GET /servidores
  # GET /servidores.json

  def index
    params[:q] ||= {}
    params[:q][:ativo_eq] = 'true' unless params[:q].key?(:ativo_eq)

    @q = Servidor.accessible_by(current_ability).includes(device: :equipamento).ransack(params[:q])
    @q.sorts = 'nome' if @q.sorts.empty?
    @search_params = @q.conditions.map { |c| [c.attributes.first, c.values.first] }.to_h

    @pagy, @servidores = pagy(@q.result, limit: 12)

    respond_to do |format|
      format.html
      format.csv do
        send_data @q.result.to_csv, filename: "concentradores-#{Time.zone.today}.csv"
      end
    end
  end

  # GET /servidores/1
  # GET /servidores/1.json
  def show
    @servidor = Servidor.find(params[:id])
    @online = @servidor.ping?

    base = @servidor.pontos
      .left_joins(:conexoes)
      .select(
        'pontos.*',
        'COUNT(conexoes.id) AS conexoes_count',
        'COUNT(CASE WHEN conexoes.bloqueado THEN 1 END) AS bloqueadas_count'
      )
      .group('pontos.id')

    @q = base.ransack(params[:q])
    @q.sorts = 'nome'
    @search_params = params[:q]&.to_unsafe_h || {}

    @pagy, @pontos = pagy(@q.result)
  end

  def backup
    @servidor.copiar_backup
    respond_to do |format|
      format.html { redirect_to @servidor, notice: t('.notice') }
      format.json { head :no_content }
    end
  end

  def backups
    if request.format == :job
      MikrotikBackupJob.perform_later
    else
      @servidores = Servidor.ativo.order(:nome)
    end
    respond_to do |format|
      format.job do
        redirect_to backups_servidores_path, notice: t('.notice')
      end
      format.html { render :backups }
      format.json { head :no_content }
    end
  end

  # GET /servidores/new
  def new
    @servidor = Servidor.new
  end

  # GET /servidores/1/edit
  def edit; end

  def mapa
    @conectadas = @servidor.conexoes
      .conectada
      .includes(:pessoa, :logradouro, :bairro, :ponto, :logradouro_pessoa)
      .where.not(latitude: nil)
      .to_json(MAPA_JSON)
    @desconectadas = @servidor.conexoes
      .desconectada
      .includes(:pessoa, :logradouro, :bairro, :ponto, :logradouro_pessoa)
      .where.not(latitude: nil)
      .to_json(MAPA_JSON)
    Rails.logger.debug @desconectadas
  end

  # POST /servidores
  # POST /servidores.json
  def create
    @servidor = Servidor.new(servidor_params)

    respond_to do |format|
      if @servidor.save
        format.html do
          redirect_to @servidor, notice: t('.notice')
        end
        format.json { render :show, status: :created, location: @servidor }
      else
        format.html { render :new }
        format.json { render json: @servidor.errors, status: :unprocessable_content }
      end
    end
  end

  # PATCH/PUT /servidores/1
  # PATCH/PUT /servidores/1.json
  def update
    respond_to do |format|
      if @servidor.update(servidor_params)
        format.html { redirect_to @servidor, notice: t('.notice') }
        format.json { render :show, status: :ok, location: @servidor }
      else
        format.html { render :edit }
        format.json { render json: @servidor.errors, status: :unprocessable_content }
      end
    end
  end

  # DELETE /servidores/1
  # DELETE /servidores/1.json
  def destroy
    @servidor.destroy
    respond_to do |format|
      format.html { redirect_to servidores_url, notice: t('.notice') }
      format.json { head :no_content }
    end
  end

  private

  # Use callbacks to share common setup or constraints between actions.
  def set_servidor
    @servidor = Servidor.find(params[:id])
  end

  # Never trust parameters from the scary internet, only allow the white list through.
  # O campo de secret é do tipo senha e nunca vem preenchido: em branco na
  # edição significa manter o valor atual.
  def servidor_params
    permitidos = params.require(:servidor).permit(
      :nome, :ip, :usuario, :senha, :api_porta, :ssh_porta, :snmp_porta,
      :snmp_comunidade, :radius_porta, :radius_secret, :ativo,
      :latitude, :longitude
    )
    permitidos.delete(:radius_secret) if action_name == 'update' && permitidos[:radius_secret].blank?
    permitidos
  end
end
