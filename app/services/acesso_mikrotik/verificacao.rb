# frozen_string_literal: true

module AcessoMikrotik
  # Confere, somente lendo, se o usuário do ERP entra num roteador e se o grupo
  # dele tem as permissões que o ERP usa.
  class Verificacao
    # api: acesso; read: consultas; write: derrubar sessões; ftp: copiar backup
    PERMISSOES = %w[api read write ftp].freeze

    Resultado = Data.define(:situacao, :detalhe) do
      def ok? = situacao == :ok
    end

    def initialize(servidor, credencial: AcessoMikrotik.do_ambiente)
      @servidor = servidor
      @credencial = credencial
    end

    def call
      faltando = PERMISSOES - permissoes
      return Resultado.new(:sem_permissao, faltando.join(', ')) if faltando.any?

      Resultado.new(:ok, nil)
    rescue MTik::Error, SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
      Resultado.new(AcessoMikrotik.login_recusado?(e) ? :login_recusado : :falha, e.message)
    end

    private

    def permissoes
      grupo = consultar('/user/print', "?name=#{@credencial.usuario}")['group']
      politica = consultar('/user/group/print', "?name=#{grupo}")['policy']

      politica.to_s.split(',')
    end

    def consultar(*comando)
      resposta = AcessoMikrotik.executar(
        credenciais: [@credencial],
        host: @servidor.ip.to_s,
        use_ssl: true,
        unencrypted_plaintext: true,
        conn_timeout: Devices::Mikrotik::CONN_TIMEOUT,
        command: comando
      )

      resposta.dig(0, 0) || {}
    end
  end
end
