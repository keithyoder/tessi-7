# frozen_string_literal: true

FactoryBot.define do
  # Enlace válido: sempre com as duas pontas (A em um Servidor, B em um Ponto).
  # A tecnologia padrão é Radio.
  factory :enlace do
    tecnologia { :Radio }

    transient do
      # Posições a montar. Usado pela factory :enlace_extremidade, que acrescenta a que falta.
      posicoes { %i[A B] }
      infraestrutura_a { nil }
      infraestrutura_b { nil }
    end

    after(:build) do |enlace, contexto|
      infraestruturas = { A: contexto.infraestrutura_a, B: contexto.infraestrutura_b }

      contexto.posicoes.each do |posicao|
        infraestrutura = infraestruturas[posicao] || FactoryBot.create(posicao == :A ? :servidor : :ponto)

        # a extremidade se acrescenta sozinha ao enlace ainda não salvo
        FactoryBot.build(:enlace_extremidade, enlace: enlace, posicao: posicao, infraestrutura: infraestrutura)
      end
    end

    trait :fibra do
      tecnologia { :Fibra }
      fibra_cor { 'verde' }
    end
  end
end
