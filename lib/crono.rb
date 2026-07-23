# frozen_string_literal: true

# require ruby dependencies
require 'optparse'
require 'socket'
require 'stringio'
require 'logger'

# require external dependencies
require 'active_record'
require 'active_support/all'
require 'zeitwerk'

# Load the gem through Zeitwerk. Two adjustments keep the loader consistent:
#   - generators/ is ignored: Rails loads generators through its own mechanism
#     and their file layout does not follow Zeitwerk's naming expectations.
#   - cli.rb inflects to CLI (an acronym) instead of the default Cli.
Zeitwerk::Loader.for_gem.tap do |loader|
  loader.ignore("#{__dir__}/generators")
  loader.inflector.inflect('cli' => 'CLI')
  loader.setup
end

module Crono
  # Mount the Rails Engine (and its Web UI) only when running inside Rails. The
  # daemon boots Rails itself later, so at gem-load time Rails may not be present.
  require_relative 'crono/engine' if defined?(Rails)

  mattr_accessor :logger
  mattr_accessor :scheduler

  def self.perform(performer, *job_args)
    PerformerProxy.new(performer, Crono.scheduler, job_args)
  end

  def self.start_watchdog # rubocop:disable Metrics/MethodLength
    usec = Integer(ENV.fetch('WATCHDOG_USEC', nil))
    return Crono.logger.error("systemd Watchdog too fast: #{usec}") if usec < 1_000_000

    sec_f = usec / 1_000_000.0
    # "It is recommended that a daemon sends a keep-alive notification message
    # to the service manager every half of the time returned here."
    ping_f = sec_f / 2
    Crono.logger.info "Pinging systemd watchdog every #{ping_f.round(1)} sec"
    Thread.new do
      loop do
        sleep ping_f
        Crono::SdNotify.watchdog
      end
    end
  end
end
