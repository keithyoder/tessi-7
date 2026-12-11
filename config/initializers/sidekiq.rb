# frozen_string_literal: true

# Redis database 2 belongs to this app. The old `tessi` app shares the server
# and uses database 0, so sharing it would let each app run the other's jobs.
redis = { url: ENV.fetch('SIDEKIQ_REDIS_URL', 'redis://localhost:6379/2') }

Sidekiq.configure_server { |config| config.redis = redis }
Sidekiq.configure_client { |config| config.redis = redis }

schedule_file = 'config/schedule.yml'

Sidekiq::Cron::Job.load_from_hash YAML.load_file(schedule_file) if File.exist?(schedule_file) && Sidekiq.server?
