# frozen_string_literal: true

namespace :mikrotik do
  desc 'Lista os roteadores onde o usuário do ambiente não entra ou não tem permissão (somente leitura)'
  task verificar_usuario: :environment do
    credencial = AcessoMikrotik.do_ambiente
    abort 'Defina MIKROTIK_USUARIO e MIKROTIK_SENHA' if credencial.nil?

    servidores = Servidor.ativo.order(:nome).to_a
    problemas = servidores.filter_map do |servidor|
      resultado = AcessoMikrotik::Verificacao.new(servidor, credencial:).call
      next if resultado.ok?

      "#{servidor.nome} (#{servidor.ip}): #{resultado.situacao} #{resultado.detalhe}"
    end

    problemas.each { |linha| puts linha }
    puts "#{servidores.size - problemas.size} de #{servidores.size} roteadores prontos"
  end
end
