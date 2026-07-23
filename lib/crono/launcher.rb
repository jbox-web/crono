# frozen_string_literal: true

module Crono
  # Launcher owns the daemon's long-running work threads and their lifecycle.
  # #run spawns three threads and #stop tears them down:
  #   - heartbeat: refreshes the process title every 5 seconds
  #   - poller:    runs due jobs at their scheduled time
  #   - socket:    answers UDP health checks (ping/pong) on the check port
  class Launcher

    include Util

    PROCTITLES = [
      proc { 'crono' },
      proc { Crono::VERSION::STRING },
    ].freeze


    def initialize(check_port:)
      @heartbeat  = nil
      @poller     = nil
      @socket     = nil
      @check_port = check_port
    end


    # rubocop:disable Performance/MethodObjectAsBlock
    def run
      @heartbeat = safe_thread('heartbeat', &method(:start_heartbeat))
      @poller    = safe_thread('poller', &method(:start_poller))
      @socket    = safe_thread('socket', &method(:start_socket))
    end
    # rubocop:enable Performance/MethodObjectAsBlock


    def stop # rubocop:disable Metrics/MethodLength
      if @heartbeat
        t = @heartbeat
        @heartbeat = nil
        t.terminate
        logger.debug('Heartbeat stopped...')
      end

      if @socket
        t = @socket
        @socket = nil
        t.terminate
        logger.debug('Socket stopped...')
      end

      if @poller # rubocop:disable Style/GuardClause
        t = @poller
        @poller = nil
        t.terminate
        logger.debug('Poller stopped...')
      end
    end


    private


      def start_heartbeat
        loop do
          heartbeat
          sleep 5
        rescue => e
          logger.error("Heartbeat error: #{e.class}: #{e.message}")
          sleep 5
        end
      end


      def heartbeat
        logger.debug('Heartbeat check')
        $0 = PROCTITLES.filter_map { |proc| proc.call(self) }.join(' ')
      end


      def start_poller # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
        loop do
          next_time, jobs = Crono.scheduler.next_jobs
          now = Time.zone.now

          if next_time > now
            t = next_time - now
            logger.debug("Sleeping for #{t}")
            sleep(t)
          end

          jobs.each(&:perform)
        rescue => e
          # A transient failure (e.g. a dropped DB connection) must not tear down
          # the whole daemon: log it and keep polling.
          logger.error("Poller error: #{e.class}: #{e.message}")
          logger.error(Array(e.backtrace).join("\n"))
          sleep 1
        end
      end


      def start_socket
        # Bind the health-check responder to loopback only: it is meant for
        # local process supervision, not to be reachable from the network.
        Socket.udp_server_loop('127.0.0.1', @check_port) do |msg, msg_src|
          resp = msg.chomp == 'ping' ? "pong\n" : msg
          msg_src.reply resp
        end
      end

  end
end
