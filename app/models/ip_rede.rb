# frozen_string_literal: true

# == Schema Information
#
# Table name: ip_redes
#
#  id         :bigint           not null, primary key
#  rede       :inet
#  subnet     :integer
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  ponto_id   :bigint
#
# Indexes
#
#  index_ip_redes_on_ponto_id  (ponto_id)
#
class IpRede < ApplicationRecord
  include Ransackable

  belongs_to :ponto

  scope :ipv4, -> { where('family(rede) = 4') }
  scope :ipv6, -> { where('family(rede) = 6') }

  # Tamanho do bloco delegado a cada cliente em faixas IPv6
  BLOCO_IPV6_PADRAO = 56

  # ocupados_count: conexões (IPv4) ou blocos /56 distintos (IPv6) em uso na faixa
  scope :with_ocupados_count, lambda {
    joins(<<~SQL.squish)
      LEFT JOIN conexoes ON conexoes.ip << ip_redes.rede OR conexoes.ipv6 <<= ip_redes.rede
    SQL
      .group('ip_redes.id')
      .select(<<~SQL.squish)
        ip_redes.*,
        COUNT(DISTINCT CASE family(ip_redes.rede)
          WHEN 4 THEN conexoes.id::text
          ELSE network(set_masklen(conexoes.ipv6, #{BLOCO_IPV6_PADRAO}))::text
        END)::integer AS ocupados_count
      SQL
  }

  validate :nao_sobrepor_faixas

  # Atributos pesquisáveis via Ransack
  RANSACK_ATTRIBUTES = %w[rede_string ponto_id familia].freeze
  RANSACK_ASSOCIATIONS = %w[ponto].freeze

  ransacker :rede_string do
    Arel.sql('rede::text')
  end

  # 4 (IPv4) ou 6 (IPv6)
  ransacker :familia, type: :integer do
    Arel.sql('family(ip_redes.rede)')
  end

  # Retorna a notação CIDR diretamente da coluna rede
  # O tipo inet do PostgreSQL armazena o CIDR completo (ex: "192.168.1.0/24")
  def cidr
    return if rede.blank?

    "#{rede}/#{rede.prefix}"
  end

  # Extrai o comprimento do prefixo da notação CIDR
  # Ex: "192.168.1.0/24" retorna 24
  def prefixo
    return if rede.blank?

    rede.prefix
  end

  # Calcula o número total de endereços IP utilizáveis na faixa
  # Para IPv4: exclui endereços de rede e broadcast
  # Para IPv6: inclui todos os endereços
  def quantidade_ips
    return @quantidade_ips if defined?(@quantidade_ips)

    @quantidade_ips = if rede.blank?
                        0
                      elsif familia == 'IPv6'
                        2**(128 - prefixo)
                      else
                        (2**(32 - prefixo)) - 2
                      end
  end

  def familia
    # Determina a versão do IP pela coluna rede
    return 'IPv6' if rede.to_s.include?(':')

    'IPv4'
  end

  # Retorna um array com todos os endereços IP da faixa
  def para_array
    return [] if rede.blank?

    rede.to_range.to_a
  end

  def ipv6?
    familia == 'IPv6'
  end

  # Quantas atribuições a faixa comporta: IPs (IPv4) ou blocos /56 (IPv6)
  def capacidade
    return quantidade_ips unless ipv6?
    return 0 if prefixo > BLOCO_IPV6_PADRAO

    2**(BLOCO_IPV6_PADRAO - prefixo)
  end

  def unidade
    ipv6? ? "blocos /#{BLOCO_IPV6_PADRAO}" : 'IPs'
  end

  # Quanto da capacidade está ocupado pelas conexões informadas.
  # Em IPv6, endereços dentro do mesmo /56 contam como um único bloco.
  def ocupados(lista = conexoes)
    return lista.size unless ipv6?

    lista.map { |conexao| conexao.ipv6.mask(BLOCO_IPV6_PADRAO) }.uniq.size
  end

  def percentual_ocupado(quantidade = ocupados)
    return 0.0 unless capacidade.positive?

    (quantidade * 100.0 / capacidade).round(1)
  end

  def conexoes
    return Conexao.where('conexoes.ipv6 <<= ?::inet', cidr) if ipv6?

    Conexao.rede_ip(cidr)
  end

  def ips_disponiveis
    ocupados = conexoes.pluck(:ip).to_a
    para_array - ocupados
  end

  # Retorna os blocos /56 (ou outro tamanho) ainda não atribuídos a um cliente
  # dentro desta faixa IPv6. NUNCA enumera endereços individuais — isso
  # explodiria em pools IPv6 (um /48 tem 2^80 endereços).
  def blocos_ipv6_disponiveis(prefixo_bloco = BLOCO_IPV6_PADRAO) # rubocop:disable Metrics/AbcSize
    return [] if rede.blank? || familia != 'IPv6'
    raise ArgumentError, "bloco /#{prefixo_bloco} não cabe num pool /#{prefixo}" if prefixo_bloco < prefixo

    total_blocos = 2**(prefixo_bloco - prefixo)
    incremento   = 2**(128 - prefixo_bloco)
    inicio       = rede.to_range.first.to_i

    ocupados = conexoes.pluck(:ipv6).map { |ip| IPAddr.new(ip.to_s) }

    (0...total_blocos).each_with_object([]) do |i, blocos|
      bloco = IPAddr.new(inicio + (i * incremento), Socket::AF_INET6).mask(prefixo_bloco)
      blocos << "#{bloco}/#{prefixo_bloco}" unless ocupados.any? { |ip| bloco.include?(ip) }
    end
  end

  # Mantém compatibilidade com código legado que usa `to_a`
  alias to_a para_array

  # Mantém compatibilidade com código legado que usa `prefix`
  alias prefix prefixo

  # Mantém compatibilidade com código legado que usa `ips_quantidade`
  alias ips_quantidade quantidade_ips

  # Mantém compatibilidade com código legado que usa `family`
  alias family familia

  def self.agrupar_conexoes(ip_redes, conexoes)
    ip_redes.each_with_object({}) do |rede, hash|
      next unless rede.rede

      cidr_range = rede.rede
      hash[rede.id] = conexoes.select do |conexao|
        conexao.ip && cidr_range.include?(conexao.ip)
      rescue IPAddr::InvalidAddressError
        false
      end
    rescue IPAddr::InvalidAddressError
      hash[rede.id] = []
    end
  end

  private

  # Valida que a faixa de IP não se sobrepõe a nenhuma faixa existente
  # Usa o operador && do PostgreSQL que retorna true se duas faixas inet se sobrepõem
  #
  # O operador && verifica se duas faixas têm algum IP em comum:
  # - '192.168.1.0/24' && '192.168.1.0/25' => true (segunda está contida na primeira)
  # - '192.168.1.0/24' && '192.168.2.0/24' => false (sem sobreposição)
  # - '192.168.1.0/24' && '192.168.1.128/25' => true (sobreposição parcial)
  def nao_sobrepor_faixas
    return if rede.blank?

    sobrepostas = IpRede
      .where.not(id: id || 0) # Exclui o próprio registro, trata novos registros com id || 0
      .where('rede && ?::inet', cidr)

    return unless sobrepostas.exists?

    # Fornece mensagem de erro útil com as faixas conflitantes
    faixas_sobrepostas = sobrepostas.map(&:cidr).join(', ')
    errors.add(:rede, "se sobrepõe à(s) faixa(s) de IP existente(s): #{faixas_sobrepostas}")
  end
end
