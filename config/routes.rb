# frozen_string_literal: true

# == Route Map
#

Rails.application.routes.draw do # rubocop:disable Metrics/BlockLength
  # Root and Welcome
  root 'welcome#index'
  get 'welcome/index'

  # Authentication
  devise_for :users, controllers: {
    sessions: 'users/sessions',
    registrations: 'users/registrations'
  }

  # Settings and Configuration
  resources :settings
  resources :token

  # Geographic Resources
  resources :estados, only: %i[index show edit update]
  resources :cidades do
    get :sici, on: :collection
  end
  resources :bairros
  resources :logradouros
  post 'localizacao/resolver_coordenadas', to: 'localizacao#resolver_coordenadas'

  # Network Infrastructure
  resources :servidores do
    get :backup, on: :member
    get :backups, on: :collection
    get :mapa, on: :member
  end
  resources :pontos do
    get :snmp, on: :collection
    member do
      get 'map', to: 'maps#ponto'
    end
  end
  resources :elementos_rede
  resources :ip_redes
  resources :fibra_redes
  resources :fibra_caixas
  resources :enlaces
  resources :autenticacoes, only: [:index]

  resources :devices, only: [] do
    resources :device_backups, only: %i[index show], as: :backups do
      get :download, on: :member
    end
  end
  # Customer Management
  resources :pessoas do
    get :autocomplete_logradouro_nome, on: :collection
  end
  resources :conexoes do
    get :suspenso, on: :collection
    get :integrar, on: :collection
  end
  resources :equipamentos

  # Plans and Services
  resources :planos
  resources :plano_enviar_atributos
  resources :plano_verificar_atributos

  # Contracts and Billing
  resources :contratos do
    get :boletos, on: :member
    get :churn, on: :collection
    get :assinatura, on: :member
    get :pendencias, on: :collection
    get :trocado, on: :member
    resource :termo, only: %i[show create], module: :contratos

    member do
      post :renovacao, to: 'contratos/renovacoes#create'
    end

    resources :pix_automatico, only: %i[new create index]
  end
  patch '/contratos/:id/assinatura' => 'contratos#update_assinatura'

  resources :faturas do
    get :liquidacao, on: :member
    get :boleto, on: :member
    get :estornar, on: :member
    get :cancelar, on: :member
    resource :nfcom, only: [:create], module: :faturas
  end
  resources :liquidacoes

  resources :pagamento_perfis do
    get 'remessa/:sequencia', action: :remessa, as: :remessa, on: :member
  end
  resources :retornos

  resources :nf21s, only: %i[show]
  resources :nf21s do
    get 'competencia/:mes', action: :competencia, as: :competencia, on: :collection
  end
  resources :nfcom_notas, only: %i[show index] do
    get 'competencia/:mes', action: :competencia, as: :competencia, on: :collection
    post 'gerar_lote', on: :collection
  end

  # Support and Service Orders
  namespace :atendimentos do
    resource :diagnostico, only: %i[show create], controller: 'diagnostico' do
      post :buscar, on: :collection
    end

    get 'painel', to: 'painel#index', as: :painel
    get 'painel/:id', to: 'painel#show', as: :painel_usuario
  end

  resources :atendimentos do
    patch :encerrar, on: :member
  end

  resources :atendimento_detalhes, only: %i[create]
  resources :os do
    resource :encerramento, only: %i[show update], controller: 'os/encerramentos'

    collection do
      resource :agendamento, only: %i[new create], controller: 'os/agendamentos'
      get 'agendamento/:data', to: 'os/agendamentos#show', as: :agendamento_dia,
                               constraints: { data: /\d{4}-\d{2}-\d{2}/ }
    end
  end
  resources :classificacoes, except: [:show]
  resources :excecoes

  # SAC
  get 'sac', to: 'sac#suspensao'
  # Pública de propósito: sem login e sem CSRF, porque não lê a requisição nem altera nada. O roteador
  # pode mandar o cliente para cá com POST. Responde na rota, sem controller, para o corpo não ir para
  # o log. O endereço é relativo para manter o protocolo (http ou https) usado pelo cliente.
  post 'sac', to: lambda { |_env|
    [303, { 'location' => '/sac', 'cache-control' => 'no-store', 'x-robots-tag' => 'noindex, nofollow' }, []]
  }
  get 'sac/inadimplencia'
  get 'sac/suspensao'
  post 'sac/liberar'

  # Viability
  resources :viablidades, only: %i[new create show]

  # Webhooks
  post '/webhooks/:token' => 'webhook_eventos#create'

  namespace :faturamento do
    # Ano - Year view
    get 'ano(/:ano)', to: 'ano#index', as: :ano, defaults: { ano: nil }

    # Mes - Month view (main operational view)
    get 'mes/:ano/:mes', to: 'mes#index', as: :mes, constraints: { mes: /[1-9]|1[0-2]/ }

    # Dia - Day detail view
    get 'dia/:data', to: 'dia#index', as: :dia, constraints: { data: /\d{4}-\d{2}-\d{2}/ }

    # Root of faturamento - redirect to current month
    root to: redirect { |_params, request|
      date = Date.current
      "/faturamento/mes/#{date.year}/#{date.month}"
    }
  end

  # Optional: Shortcut from application root
  # Uncomment if you want /faturamento to be easily accessible
  get 'faturamento', to: redirect { |_params, request|
    date = Date.current
    "/faturamento/mes/#{date.year}/#{date.month}"
  }
end
