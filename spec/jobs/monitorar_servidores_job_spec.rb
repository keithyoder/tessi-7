# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MonitorarServidoresJob do
  it 'roda em intervalo menor que os 10 minutos em que as telas consideram o roteador online' do
    agenda = YAML.load_file(Rails.root.join('config/schedule.yml'))
    entrada = agenda.values.find { |job| job['class'] == described_class.name }
    primeira = Fugit.parse_cron(entrada['cron']).next_time(Time.utc(2026, 3, 14, 13))
    segunda = Fugit.parse_cron(entrada['cron']).next_time(primeira)

    expect(segunda - primeira).to eq(5.minutes)
  end
end
