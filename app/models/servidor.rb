# frozen_string_literal: true

# == Schema Information
#
# Table name: servidores
#
#  id              :bigint           not null, primary key
#  api_porta       :integer
#  ativo           :boolean
#  equipamento     :string
#  ip              :inet
#  ipv6            :inet
#  latitude        :decimal(10, 6)
#  longitude       :decimal(10, 6)
#  nome            :string
#  radius_porta    :integer
#  radius_secret   :string
#  senha           :string
#  snmp_comunidade :string
#  snmp_porta      :integer
#  ssh_porta       :integer
#  up              :boolean
#  usuario         :string
#  versao          :string
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#
class Servidor < ApplicationRecord
  require 'csv'
  require 'cgi'
  include Ransackable
  include Deviceable

  has_many :pontos, dependent: :restrict_with_exception
  has_many :conexoes, through: :pontos
  has_many :autenticacoes, through: :pontos
  has_many :os, as: :infraestrutura, dependent: :nullify
  has_one_attached :backup

  scope :ativo, -> { where('ativo') }

  RANSACK_ATTRIBUTES = %w[nome ativo].freeze
  RANSACK_ASSOCIATIONS = %w[].freeze

  def self.to_csv
    attributes = %w[id nome ip ativo api_porta ssh_porta snmp_porta snmp_comunidade]
    CSV.generate(headers: true) do |csv|
      csv << attributes

      find_each do |servidor|
        csv << attributes.map { |attr| servidor.send(attr) }
      end
    end
  end

  def mk_command(command)
    return unless usuario.present? && senha.present?

    MTik.command(
      host: ip.to_s,
      user: usuario,
      pass: senha,
      use_ssl: true,
      unencrypted_plaintext: true,
      command:
    )
  end

  def desconectar_hotspot(usuario)
    remover_sessao('/ip/hotspot/active', "?user=#{usuario}")
  end

  def desconectar_pppoe(usuario)
    remover_sessao('/ppp/active', '=.proplist=.id', "?name=#{usuario}")
  end

  def ppp_users
    users = mk_command('/ppp/active/print')
    (users[0].count - 1).to_s
  rescue StandardError => e
    e.message
  end

  def hotspot_users
    users = mk_command('/ip/hotspot/active/print')
    (users[0].count - 1).to_s
  rescue StandardError => e
    e.message
  end

  def system_info
    result = mk_command('/system/resource/print')[0][0]
    result.slice('uptime', 'version', 'cpu-load', 'board-name')
  rescue StandardError
    nil
  end

  def ping?
    check = Net::Ping::External.new(ip.to_s)
    check.ping?
  end

  def autenticando?
    autenticacoes.where('authdate > ?', 12.hours.ago).any?
  end

  def copiar_backup
    login = "#{CGI.escape(usuario)}:#{CGI.escape(senha)}"
    filename = ERB::Util.url_encode(nome)
    fi = URI.open("ftp://#{login}@#{ip}/#{filename}-backup.rsc")
    backup.attach(io: fi, filename: "#{nome}-backup.rsc")
  end

  def backup_status
    return unless backup.attached?

    if backup.created_at > 1.week.ago
      'primary'
    elsif backup.created_at > 2.weeks.ago
      'warning'
    else
      'danger'
    end
  end

  def to_s
    nome
  end

  private

  def remover_sessao(menu, *filtro)
    resposta = mk_command(["#{menu}/print", *filtro])
    return Rails.logger.warn("Servidor #{id} sem usuário ou senha: sessão não derrubada") if resposta.nil?

    sessao = resposta.dig(0, 0, '.id')
    return if sessao.blank?

    mk_command(["#{menu}/remove", "=.id=#{sessao}"])
  rescue MTik::Error, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ETIMEDOUT, SocketError => e
    Rails.logger.warn("Servidor #{id}: sessão não derrubada (#{e.class}: #{e.message})")
  end
end
