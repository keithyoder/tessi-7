# frozen_string_literal: true

FactoryBot.define do
  # Criada sozinha, a extremidade ganha um enlace novo já com a outra ponta,
  # porque um enlace só é válido com exatamente duas.
  factory :enlace_extremidade do
    posicao { :A }
    infraestrutura factory: :servidor
    enlace do
      association :enlace, strategy: :build, posicoes: [posicao.to_sym == :A ? :B : :A]
    end

    after(:build) do |extremidade|
      enlace = extremidade.enlace
      # em um enlace já salvo, acrescentar à coleção gravaria a extremidade durante o build
      next unless enlace&.new_record?

      enlace.extremidades << extremidade unless enlace.extremidades.include?(extremidade)
    end
  end
end
