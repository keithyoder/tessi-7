# frozen_string_literal: true

# Credenciais de acesso aos roteadores MikroTik. O usuário do ERP vem do ambiente
# (MIKROTIK_USUARIO e MIKROTIK_SENHA); as credenciais gravadas nos cadastros
# continuam valendo enquanto houver roteador sem esse usuário.
module AcessoMikrotik
  Credencial = Data.define(:usuario, :senha, :origem) do
    # A senha não pode aparecer em log nem em relatório de erro
    def inspect = "#<AcessoMikrotik::Credencial origem=#{origem}>"
    alias_method :to_s, :inspect
  end

  class << self
    def credencial(usuario, senha, origem)
      Credencial.new(usuario:, senha:, origem:) if usuario.present? && senha.present?
    end

    def do_ambiente
      credencial(ENV.fetch('MIKROTIK_USUARIO', nil), ENV.fetch('MIKROTIK_SENHA', nil), 'ambiente')
    end

    # Executa o comando com a primeira credencial que o roteador aceitar. Devolve
    # nil, sem conectar, quando não há nenhuma.
    def executar(credenciais:, **argumentos)
      com_alternativas(argumentos[:host], credenciais, ->(erro) { login_recusado?(erro) }) do |credencial|
        MTik.command(user: credencial.usuario, pass: credencial.senha, **argumentos)
      end
    end

    # Só passa para a próxima credencial quando o erro é de login recusado: com o
    # roteador fora do ar, insistir apenas dobraria o tempo de espera.
    def com_alternativas(host, credenciais, recusa)
      candidatas = credenciais.compact.uniq { |c| [c.usuario, c.senha] }

      candidatas.each.with_index(1) do |credencial, tentativa|
        return yield(credencial)
      rescue StandardError => e
        raise unless recusa.call(e) && tentativa < candidatas.size

        Rails.logger.warn(
          "Roteador #{host} recusou a credencial de origem '#{credencial.origem}'; tentando a próxima"
        )
      end

      nil
    end

    def login_recusado?(erro)
      erro.is_a?(MTik::Error) &&
        erro.message.start_with?('Login failed') &&
        erro.message.exclude?('Unable to connect')
    end
  end
end
