# frozen_string_literal: true

module Devices
  class Mikrotik < Device
    store_accessor :properties,
                   :board_name, :serial_number, :uptime, :cpu_load,
                   :ppp_users_count, :hotspot_users_count

    # Segundos para abrir a conexão. O padrão da gem (60) faria poucos
    # roteadores fora do ar segurarem o MonitorarServidoresJob por vários minutos.
    CONN_TIMEOUT = 5

    # Sem isto a gem cancela a consulta ao chegar a 1000 respostas
    SEM_LIMITE = 0

    # Donos que recebem o usuário do ERP. Um device de Conexao está na casa do
    # cliente, e a senha dos roteadores nunca pode ser enviada para lá.
    DONOS_DA_REDE = %w[Servidor Ponto EnlaceExtremidade ElementoRede].freeze

    def mk_command(command, **opcoes)
      AcessoMikrotik.executar(
        credenciais: credenciais_mikrotik,
        host: ip,
        use_ssl: true,
        unencrypted_plaintext: true,
        conn_timeout: CONN_TIMEOUT,
        command:,
        **opcoes
      )
    end

    def desconectar_hotspot(usuario)
      id = mk_command(['/ip/hotspot/active/print', "?user=#{usuario}"])[0][0]['.id']
      mk_command(['/ip/hotspot/active/remove', "=.id=#{id}"])
    rescue MTik::Error, Errno::ECONNREFUSED, Errno::EHOSTUNREACH => e
      Rails.logger.info e.message
    end

    def desconectar_pppoe(usuario)
      id = mk_command(['/ppp/active/print', '=.proplist=.id', "?name=#{usuario}"])[0][0]['.id']
      mk_command(['/ppp/active/remove', "=.id=#{id}"])
    rescue MTik::Error, Errno::ECONNREFUSED, Errno::EHOSTUNREACH => e
      Rails.logger.info e.message
    end

    def ppp_users
      contar_registros(mk_command('/ppp/active/print', limit: SEM_LIMITE))&.to_s
    rescue StandardError => e
      e.message
    end

    def hotspot_users
      contar_registros(mk_command('/ip/hotspot/active/print', limit: SEM_LIMITE))&.to_s
    rescue StandardError => e
      e.message
    end

    def system_info
      result = mk_command('/system/resource/print')[0][0]
      result.slice('uptime', 'version', 'cpu-load', 'board-name')
    rescue StandardError
      nil
    end

    def routerboard_info
      result = mk_command('/system/routerboard/print')[0][0]
      result&.slice('model', 'serial-number')
    rescue StandardError
      nil
    end

    def ping?
      Net::Ping::External.new(ip).ping?
    end

    # Cada registro vem em uma sentença !re. O !trap indica consulta recusada,
    # que não é o mesmo que nenhum usuário conectado.
    def contar_registros(resposta)
      sentencas = resposta[0]
      return if sentencas.any? { |sentenca| sentenca.key?('!trap') }

      sentencas.count { |sentenca| sentenca.key?('!re') }
    end

    # Em caso de falha ppp_users e hotspot_users devolvem nil ou a mensagem de
    # erro, que vira nil aqui para não substituir a última contagem
    def contagens_de_usuarios
      {
        ppp_users_count: Integer(ppp_users, exception: false),
        hotspot_users_count: Integer(hotspot_users, exception: false)
      }
    end

    # Retorna false, sem alterar as leituras gravadas, quando o roteador não
    # responde ou quando faltam credenciais para consultá-lo.
    def atualizar!
      info  = system_info.presence
      placa = routerboard_info.presence
      return false if info.nil? && placa.nil?

      attrs = { last_seen_at: Time.current }

      if info
        attrs[:firmware]   = info['version']
        attrs[:board_name] = info['board-name']
        attrs[:uptime]     = info['uptime']
        attrs[:cpu_load]   = info['cpu-load']&.to_i

        if (board = info['board-name']).present?
          equipamento = Equipamento.find_by(fabricante: 'Mikrotik', modelo: board)
          attrs[:equipamento_id] = equipamento.id if equipamento
          Rails.logger.warn("Board Mikrotik desconhecido: #{board}") if equipamento.nil?
        end
      end

      novo_serial = placa&.dig('serial-number')
      if novo_serial.present? && serial_number.present? && novo_serial != serial_number
        return substituir_hardware!(novo_serial)
      end

      attrs[:serial_number] = novo_serial if novo_serial.present?
      update!(attrs.merge(contagens_de_usuarios).compact)
    rescue MTik::Error, Errno::ECONNREFUSED, Errno::EHOSTUNREACH => e
      Rails.logger.warn("Falha ao atualizar Mikrotik device #{id} (#{ip}): #{e.message}")
      false
    end

    private

    # Próprias do device, depois o usuário do ERP, depois o cadastro do dono
    def credenciais_mikrotik
      proprias = (usuario.present? || senha.present?) &&
                 AcessoMikrotik.credencial(effective_user, effective_password, 'device')
      ambiente = AcessoMikrotik.do_ambiente if deviceable_type.in?(DONOS_DA_REDE)

      [proprias || nil, ambiente, AcessoMikrotik.credencial(default_user, default_password, 'cadastro')].compact
    end

    # Nem todo dono tem credenciais (ElementoRede e EnlaceExtremidade não têm)
    def default_user     = deviceable.try(:usuario)
    def default_password = deviceable.try(:senha)

    # Serial mudou => hardware físico foi trocado. Desassocia o device antigo
    # (preservando seu histórico) e cria um device novo para o mesmo deviceable,
    # com as credenciais próprias do antigo: o dono pode não ter nenhuma.
    def substituir_hardware!(novo_serial)
      alvo = deviceable
      Rails.logger.warn(
        "Serial mudou em #{alvo.class.name} ##{alvo.id} (#{alvo.nome}): " \
        "#{serial_number} -> #{novo_serial}. Substituindo device."
      )

      update!(deviceable: nil)

      novo = Devices::Mikrotik.create!(deviceable: alvo, serial_number: novo_serial, usuario:, senha:)
      novo.atualizar!
    end
  end
end
