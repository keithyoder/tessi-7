# frozen_string_literal: true

module Conexoes
  # Identifica a conexão que está usando um endereço: IPv4 pelo campo `ip`,
  # IPv6 pelo prefixo delegado (campo `ipv6`), do mais específico para o menos.
  # Um IPv6 gravado sem máscara vale como o /56 que o contém.
  # Retorna nil quando o endereço não leva a exatamente uma conexão.
  #
  # O endereço IPv6 da sessão PPPoE (radacct) não é considerado: os equipamentos
  # do cliente usam o prefixo delegado, e o /64 da sessão vem de um pool.
  class IdentificarPorEnderecoService
    # Prefixos mais amplos que o delegado por cliente são tratados como erro de cadastro
    MASCARA_MINIMA_IPV6 = IpRede::BLOCO_IPV6_PADRAO

    PREFIXO_IPV6 = <<~SQL.squish.freeze
      CASE masklen(conexoes.ipv6)
        WHEN 128 THEN network(set_masklen(conexoes.ipv6, #{IpRede::BLOCO_IPV6_PADRAO}))
        ELSE conexoes.ipv6::cidr
      END
    SQL

    def self.call(endereco)
      new(endereco).call
    end

    def initialize(endereco)
      @endereco = endereco.to_s
    end

    def call
      ip = interpretar
      return if ip.nil?

      ip.ipv4? ? por_ipv4(ip) : por_prefixo(ip)
    end

    private

    def interpretar
      return if @endereco.include?('/') || @endereco.include?('%')

      ip = IPAddr.new(@endereco)
      ip.ipv4_mapped? ? ip.native : ip
    rescue IPAddr::Error
      nil
    end

    # host() ignora a máscara, para que um registro com /24 também conte
    def por_ipv4(ip)
      unica(Conexao.where('host(conexoes.ip) = ?', ip.to_s).limit(2).to_a)
    end

    def por_prefixo(ip)
      candidatas = Conexao
        .where("(#{PREFIXO_IPV6}) >>= ?::inet", ip.to_s)
        .where("masklen(#{PREFIXO_IPV6}) >= ?", MASCARA_MINIMA_IPV6)
        .select("conexoes.*, masklen(#{PREFIXO_IPV6}) AS mascara")
        .order(Arel.sql("masklen(#{PREFIXO_IPV6}) DESC"))
        .limit(2)
        .to_a

      unica(candidatas.select { |conexao| conexao[:mascara] == candidatas.first[:mascara] })
    end

    def unica(conexoes)
      conexoes.first if conexoes.one?
    end
  end
end
