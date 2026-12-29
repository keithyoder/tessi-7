# frozen_string_literal: true

# Simula um agente SNMPv1 a partir de um hash { oid numérica => valor }, sem
# tocar a rede. OIDs ausentes respondem Null, como num equipamento real; o walk
# devolve só o que está dentro do ramo pedido.
module AgenteSnmpHelpers
  def simular_agente_snmp(respostas)
    mib = SNMP::MIB.new
    mib.load_module('SNMPv2-SMI')
    mib.load_module('SNMPv2-MIB')
    varbinds = respostas.map do |oid, valor|
      SNMP::VarBind.new(oid, SNMP::OctetString.new(valor)).with_mib(mib)
    end

    agente = instance_double(SNMP::Manager)
    allow(SNMP::Manager).to receive(:open).and_yield(agente)
    allow(agente).to receive(:get) do |oids|
      SNMP::Response.new(1, SNMP::VarBindList.new(oids.map { |oid| responder(varbinds, mib, oid) }))
    end
    allow(agente).to receive(:walk) do |ramo, &bloco|
      raiz = mib.oid(ramo)
      varbinds.select { |vb| vb.name != raiz && vb.name.subtree_of?(raiz) }.sort_by(&:name).each(&bloco)
    end
    agente
  end

  private

  def responder(varbinds, mib, oid)
    nome = mib.oid(oid)
    varbinds.find { |vb| vb.name == nome } || SNMP::VarBind.new(nome, SNMP::Null).with_mib(mib)
  end
end
