# frozen_string_literal: true

module SacHelper
  SAC_TELEFONE = '87 99921-1228'
  SAC_TELEFONE_LINK = 'tel:+5587999211228'

  # Embutido na página: o cliente bloqueado não alcança arquivos de fora
  def sac_logo
    @sac_logo ||= begin
      svg = Rails.root.join('app/assets/images/logo-cores.svg').binread
      "data:image/svg+xml;base64,#{Base64.strict_encode64(svg)}"
    end
  end

  def sac_mes(fatura)
    l(fatura.vencimento, format: '%B').downcase
  end

  def sac_fim_do_prazo(data)
    "#{l(data, format: '%d/%m')} às 23:59"
  end

  def sac_qr_code(codigos)
    lado, caminho = codigos.qr_code
    tag.svg(caminho.html_safe, # rubocop:disable Rails/OutputSafety
            class: 'qr', role: 'img', 'aria-label': 'QR code Pix',
            viewBox: "0 0 #{lado} #{lado}", 'shape-rendering': 'crispEdges')
  end

  def sac_faturas_em_aberto(quantidade)
    "#{quantidade} #{quantidade == 1 ? 'fatura' : 'faturas'} em aberto"
  end
end
