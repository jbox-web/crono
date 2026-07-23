# frozen_string_literal: true

# Fail fast: by default let an unhandled exception in ANY thread abort the whole
# daemon rather than silently killing a single worker thread. Individual job
# threads deliberately opt out of this (Thread.current.abort_on_exception = false
# in Crono::Job#perform) so that one failing job cannot bring the process down.
Thread.abort_on_exception = true

module Crono
  # Crono::CLI - The main class for the crono daemon exacutable `bin/crono`
  class CLI # rubocop:disable Metrics/ClassLength
    include Singleton
    include Util

    attr_accessor :config, :launcher

    def initialize
      self.config = Config.new
      self.logfile = $stdout
      Crono.scheduler = Scheduler.new
    end


    def parse(args = ARGV)
      parse_options(args)
      initialize_logger
    end


    def run # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
      # Self-pipe trick: a signal handler may only do async-signal-safe work, so
      # it merely writes the signal name into this pipe. The main loop (#launch)
      # reads it back and handles the signal in normal execution context.
      self_read, self_write = IO.pipe

      sigs = %w[INT TERM]
      sigs.each do |sig|
        trap sig do
          self_write.puts(sig)
        end
      rescue ArgumentError
        puts "Signal #{sig} not supported"
      end

      # <dirty_patch>
      # Require those files manually since they won't be loaded by Rails
      # when running *bin/crono* command on app side
      # </dirty_patch>
      require_relative '../../app/models/crono/application_record'
      require_relative '../../app/models/crono/crono_job'

      load_rails

      Cronotab.process(File.expand_path(config.cronotab))

      unless have_jobs?
        logger.error "You have no jobs in you cronotab file #{config.cronotab}"
        return
      end

      print_banner

      fire_event(:startup, reraise: true)

      launch(self_read)
    end


    def integrate_with_systemd # rubocop:disable Metrics/AbcSize,Metrics/MethodLength
      return unless ENV['NOTIFY_SOCKET']

      Crono.logger.info 'Enabling systemd notification integration'

      cli.config.on(:startup) do
        Crono.logger.debug 'Emit systemd startup event'
        Crono::SdNotify.ready
      end

      cli.config.on(:shutdown) do
        Crono.logger.debug 'Emit systemd shutdown event'
        Crono::SdNotify.stopping
      end

      if Crono::SdNotify.watchdog? # rubocop:disable Style/GuardClause
        Crono.logger.debug 'Start systemd watchdog'
        Crono.start_watchdog
      end
    end


    private


      def parse_options(args) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
        parser = OptionParser.new do |opts|
          opts.banner = 'Usage: crono [options]'

          opts.on('-C', '--cronotab PATH', "Path to cronotab file (Default: #{config.cronotab})") do |cronotab|
            config.cronotab = cronotab
          end

          opts.on '-e', '--environment ENV', "Application environment (Default: #{config.environment})" do |env|
            config.environment = env
          end

          opts.on '-p', '--port PORT', "UDP check port (Default: #{config.check_port})" do |port|
            config.check_port = Integer(port)
          end

          opts.on '-v', '--verbose', 'Print more verbose output' do |verbose|
            config.verbose = verbose.nil? || verbose
          end
        end
        parser.parse!(args)
        parser
      end


      def initialize_logger
        Crono.logger.level = ::Logger::DEBUG if config.verbose
      end


      def load_rails
        ENV['RACK_ENV']  = 'none'
        ENV['RAILS_ENV'] = config.environment
        require 'rails'
        require File.expand_path('config/environment.rb')
        ::Rails.application.eager_load!
      end


      def print_banner
        logger.info "Loading Crono #{Crono::VERSION::STRING}"
        logger.info "Running in #{RUBY_DESCRIPTION}"

        logger.info 'Jobs:'
        Crono.scheduler.jobs.each do |job|
          logger.info "'#{job.performer}' with rule '#{job.period.description}' next time will perform at #{job.next}"
        end
      end


      def have_jobs? # rubocop:disable Naming/PredicatePrefix
        Crono.scheduler.jobs.present?
      end


      def launch(self_read) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
        @launcher = Crono::Launcher.new(check_port: config.check_port)

        begin
          launcher.run

          while (readable_io = IO.select([self_read])) # rubocop:disable Lint/IncompatibleIoSelectWithFiberScheduler
            signal = readable_io.first[0].gets.strip
            handle_signal(signal)
          end
        rescue Interrupt
          logger.info 'Shutting down'
          fire_event(:shutdown, reverse: true)
          launcher.stop
          logger.info 'Bye!'

          exit(0)
        end
      end


      SIGNAL_HANDLERS = {
        # Ctrl-C in terminal
        'INT' => ->(_cli) { raise Interrupt },
        # TERM is the signal that Crono must exit.
        # Heroku sends TERM and then waits 30 seconds for process to exit.
        'TERM' => ->(_cli) { raise Interrupt },
      }.freeze
      private_constant :SIGNAL_HANDLERS

      def handle_signal(sig)
        logger.debug "Got #{sig} signal"
        SIGNAL_HANDLERS[sig].call(self)
      end

  end
end
