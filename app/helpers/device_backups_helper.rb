# frozen_string_literal: true

# == Schema Information
#
# Table name: device_backups
#
#  id         :bigint           not null, primary key
#  checksum   :string           not null
#  config     :text             not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  device_id  :bigint           not null
#
# Indexes
#
#  index_device_backups_on_device_id  (device_id)
#
# Foreign Keys
#
#  fk_rails_...  (device_id => devices.id)
#
module DeviceBackupsHelper
  # Página do dono do device. Um dono sem página própria (ElementoRede, por
  # enquanto) e um device desvinculado levam à lista de backups.
  def caminho_do_dono(device)
    case device.deviceable
    when Servidor, Ponto, Conexao then polymorphic_path(device.deviceable)
    when EnlaceExtremidade then enlace_path(device.deviceable.enlace_id)
    else device_backups_path(device)
    end
  end

  def diff_line_class(line)
    case line[0]
    when '+' then 'diff-add'
    when '-' then 'diff-remove'
    when '@' then 'diff-hunk'
    else          'diff-context'
    end
  end
end
