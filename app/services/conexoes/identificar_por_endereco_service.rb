# frozen_string_literal: true

module Conexoes
  # Identifica a conexão que está usando um endereço: IPv4 pelo campo `ip`,
  # IPv6 pelo prefixo delegado (campo `ipv6`), do mais específico para o menos.
  # Retorna nil quando o endereço não leva a exatamente uma conexão.
  #
  # O endereço IPv6 da sessão PPPoE (radacct) não é considerado: os equipamentos
  # do cliente usam o prefixo delegado, e o /64 da sessão vem de um pool.
  class IdentificarPorEnderecoService
    # Prefixos mais amplos que isto são tratados como erro de cadastro
    MASCARA_MINIMA_IPV6 = 48

    def self.call(endereco)
      new(endereco).call
    end

    def initialize(endereco)
      @endereco = endereco.to_s
    end

    def call
      ip = interpretar
      return if ip.nil?

      ip.ipv4? ? unica(Conexao.where(ip: ip.to_s).limit(2).to_a) : por_prefixo(ip)
    end

    private

    def interpretar
      return if @endereco.include?('/') || @endereco.include?('%')

      ip = IPAddr.new(@endereco)
      ip.ipv4_mapped? ? ip.native : ip
    rescue IPAddr::Error
      nil
    end

    def por_prefixo(ip)
      candidatas = Conexao
        .where('conexoes.ipv6 >>= ?::inet AND masklen(conexoes.ipv6) >= ?', ip.to_s, MASCARA_MINIMA_IPV6)
        .select('conexoes.*, masklen(conexoes.ipv6) AS mascara')
        .order(Arel.sql('masklen(conexoes.ipv6) DESC'))
        .limit(2)
        .to_a

      unica(candidatas.select { |conexao| conexao[:mascara] == candidatas.first[:mascara] })
    end

    def unica(conexoes)
      conexoes.first if conexoes.one?
    end
  end
end
