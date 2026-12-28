# frozen_string_literal: true

module ExcecoesHelper
  def excecao_tipo_badge(excecao)
    case excecao.tipo
    when 'Desbloqueio' then excecao_badge('Desbloqueio', 'bg-primary', 'bi-unlock')
    when 'Bloqueio' then excecao_badge('Bloqueio', 'bg-warning text-dark', 'bi-lock')
    else tag.span('—', class: 'text-muted')
    end
  end

  def excecao_situacao_badge(excecao)
    vigente = excecao.valido_ate.present? && excecao.valido_ate >= Time.zone.today

    tag.span(vigente ? 'Vigente' : 'Expirada', class: "badge #{vigente ? 'bg-success' : 'bg-danger'}")
  end

  private

  def excecao_badge(texto, classes, icone)
    tag.span(class: "badge #{classes}") do
      safe_join([tag.i(class: "bi #{icone} me-1"), texto])
    end
  end
end
