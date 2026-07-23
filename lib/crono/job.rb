# frozen_string_literal: true

module Crono
  # Crono::Job represents a Crono job
  class Job # rubocop:disable Metrics/ClassLength
    include Util

    # Upper bound on the number of log lines persisted per job when no explicit
    # `truncate_log` option is given. Prevents the crono_jobs.log column from
    # growing without bound (and each save from reading back an ever-larger blob).
    DEFAULT_LOG_LINES = 10_000

    attr_accessor :performer, :period, :job_args, :last_performed_at, :job_options,
                  :next_performed_at, :job_log, :job_logger, :healthy, :execution_interval

    def initialize(performer, period, job_args, job_options = nil) # rubocop:disable Metrics/AbcSize
      self.execution_interval = 0.minutes
      self.performer = performer
      self.period = period
      self.job_args = JSON.generate(job_args)
      self.job_log = StringIO.new
      self.job_logger = Logger.new(job_log)
      self.job_options = job_options || {}
      self.next_performed_at = period.next
      @semaphore = Mutex.new
    end

    def next
      return next_performed_at if next_performed_at.future?

      Time.zone.now
    end

    def description
      "Perform #{performer} #{period.description}"
    end

    def job_id
      description
    end

    def perform
      return Thread.new {} if perform_before_interval? # rubocop:disable Lint/EmptyBlock

      log "Perform #{performer}"
      self.last_performed_at = Time.zone.now
      self.next_performed_at = period.next(since: last_performed_at)

      # Isolate the job thread: a fatal error in a single job (including
      # non-StandardError raised outside our rescue) must never abort the
      # whole daemon via the global Thread.abort_on_exception setting.
      Thread.new do
        Thread.current.abort_on_exception = false
        perform_job
      end
    end

    def save
      @semaphore.synchronize do
        update_model
        clear_job_log
        ActiveRecord::Base.connection_handler.clear_active_connections!
      end
    end

    def load
      self.last_performed_at = model.last_performed_at
      self.next_performed_at = period.next(since: last_performed_at)
    end

    private

      def clear_job_log
        job_log.truncate(job_log.rewind)
      end

      def truncate_log(log)
        limit = job_options[:truncate_log] || DEFAULT_LOG_LINES
        log.lines.last(limit).join
      end

      def update_model
        saved_log = model.reload.log || ''
        log_to_save = saved_log + job_log.string
        log_to_save = truncate_log(log_to_save)
        model.update(last_performed_at: last_performed_at, log: log_to_save, healthy: healthy)
      end

      def perform_job
        performer.new.perform(*JSON.parse(job_args))
      rescue StandardError => e
        handle_job_fail(e)
      else
        handle_job_success
      ensure
        save
      end

      def handle_job_fail(exception)
        finished_time_sec = format('%.2f', Time.zone.now - last_performed_at)
        self.healthy = false
        log_error "Finished #{performer} in #{finished_time_sec} seconds with error: #{exception.message}"
        log_error Array(exception.backtrace).join("\n")
      end

      def handle_job_success
        finished_time_sec = format('%.2f', Time.zone.now - last_performed_at)
        self.healthy = true
        log "Finished #{performer} in #{finished_time_sec} seconds"
      end

      def log_error(message)
        log(message, Logger::ERROR)
      end

      def log(message, severity = Logger::INFO)
        @semaphore.synchronize do
          logger&.add(severity, message)
          job_logger.add(severity, message)
        end
      end

      def model
        # find_or_create_by keeps the uniqueness validation meaningful, but under
        # a multi-node race two daemons can both miss the row and both INSERT;
        # the loser hits the unique index, so recover by re-finding the row.
        @model ||= Crono::CronoJob.find_or_create_by(job_id: job_id)
      rescue ActiveRecord::RecordNotUnique
        @model = Crono::CronoJob.find_by(job_id: job_id)
      end

      def perform_before_interval? # rubocop:disable Metrics/CyclomaticComplexity, Metrics/AbcSize, Metrics/MethodLength, Metrics/PerceivedComplexity
        return false if execution_interval == 0.minutes

        return true if last_performed_at.present? && last_performed_at > execution_interval.ago

        if model.updated_at.present? && model.created_at != model.updated_at && model.updated_at > execution_interval.ago
          return true
        end

        Crono::CronoJob.transaction do
          job_record = Crono::CronoJob.where(job_id: job_id).lock(true).first

          return true if  job_record.updated_at.present? &&
                          job_record.updated_at != job_record.created_at &&
                          job_record.updated_at > execution_interval.ago

          job_record.touch

          return true unless job_record.save
        end

        # Means that this node is permit to perform the job.
        false
      end

  end
end
