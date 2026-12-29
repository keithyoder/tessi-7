# frozen_string_literal: true

FactoryBot.define do
  # ElementoRede só é gravado como uma das subclasses
  factory :switch do
    sequence(:nome) { |n| "Switch #{n}" }
    ip { '192.0.2.50' }

    trait :nao_gerenciavel do
      gerenciavel { false }
      ip { nil }
    end
  end

  factory :olt do
    sequence(:nome) { |n| "OLT #{n}" }
  end

  factory :roteador do
    sequence(:nome) { |n| "Roteador #{n}" }
    ip { '192.0.2.51' }
  end

  factory :radio do
    sequence(:nome) { |n| "Rádio #{n}" }
    ip { '192.0.2.52' }
  end
end
