# frozen_string_literal: true

require 'rqrcode'

module Sac
  # Códigos que o cliente usa para pagar uma fatura. Cada um é nil quando não existe.
  class CodigosDePagamento
    BANCOS_COM_BOLETO_PROPRIO = [1, 33, 104].freeze
    BANCO_EFI = 364
    DIGITOS_DA_LINHA = 47

    def initialize(fatura)
      @fatura = fatura
    end

    def pix
      @fatura.pix.presence
    end

    # Retorna [lado, caminho SVG] do QR code, um quadrado de `lado` módulos
    def qr_code
      return unless pix

      qr = RQRCode::QRCode.new(pix, level: :m)
      [qr.qrcode.module_count, qr.as_svg(module_size: 1, use_path: true, standalone: false)]
    end

    def linha_digitavel
      return @linha_digitavel if defined?(@linha_digitavel)

      @linha_digitavel = case @fatura.pagamento_perfil.banco
                         when BANCO_EFI then linha_emitida_pela_efi
                         when *BANCOS_COM_BOLETO_PROPRIO then linha_calculada
                         end
    end

    def nenhum?
      pix.nil? && linha_digitavel.nil?
    end

    private

    # A Efí devolve a linha digitável no campo `barcode`, gravado na coluna `codigo_de_barras`.
    # O método de mesmo nome na Fatura recalcula o código e pode não bater com o emitido.
    def linha_emitida_pela_efi
      linha = @fatura[:codigo_de_barras].to_s
      linha if linha.gsub(/\D/, '').length == DIGITOS_DA_LINHA
    end

    def linha_calculada
      @fatura.linha_digitavel
    rescue StandardError => e
      Rails.logger.error("SAC: sem linha digitável para a fatura ##{@fatura.id}: #{e.class}")
      nil
    end
  end
end
