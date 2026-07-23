# frozen_string_literal: true

module Crono
  # Scheduler is a container for job list and queue
  class Scheduler
    attr_accessor :jobs

    def initialize
      self.jobs = []
    end

    def add_job(job)
      job.load
      jobs << job
    end

    # Returns the soonest-due batch as a [time, jobs] pair: the earliest #next
    # time across all jobs, and every job sharing that time. The poller sleeps
    # until `time`, then performs `jobs`.
    def next_jobs
      jobs.group_by(&:next).sort_by { |time, _| time }.first # rubocop:disable Style/RedundantSort
    end
  end
end
