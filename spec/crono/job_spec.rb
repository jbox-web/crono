# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Crono::Job do
  let(:period) { Crono::Period.new(2.day, at: '15:00') }
  let(:job_args) { [{ some: 'data' }] }
  let(:job) { described_class.new(TestJob, period, []) }
  let(:job_with_args) { described_class.new(TestJob, period, job_args) }
  let(:failing_job) { described_class.new(TestFailingJob, period, []) }

  it 'contains performer and period' do
    expect(job.performer).to be TestJob
    expect(job.period).to be period
  end

  it 'contains data as JSON String' do
    expect(job_with_args.job_args).to eq '[{"some":"data"}]'
  end

  describe '#next' do
    it 'returns next performing time according to period' do
      expect(job.next).to eql period.next
    end

    it 'returns the current time when the scheduled time has already passed' do
      job.next_performed_at = 1.hour.ago

      expect(job.next).to be_within(1.second).of(Time.zone.now)
    end
  end

  describe '#perform' do
    it 'runs performer in separate thread' do
      expect(job).to receive(:save)
      thread = job.perform.join
      expect(thread).to be_stop
    end

    it 'saves performin errors to log' do
      thread = failing_job.perform.join
      expect(thread).to be_stop
      saved_log = Crono::CronoJob.find_by(job_id: failing_job.job_id).log
      expect(saved_log).to include 'Some error'
    end

    it 'sets Job#healthy to false if perform with error' do
      failing_job.perform.join
      expect(failing_job.healthy).to be false
    end

    it 'executes one' do
      job.execution_interval = 5.minutes

      expect(job).to receive(:perform_job).once
      job.perform.join
      thread = job.perform.join
      expect(thread).to be_stop
    end

    it 'executes twice' do
      job.execution_interval = 0.minutes

      expect(job).to receive(:perform_job).twice
      job.perform.join
      thread = job.perform.join
      expect(thread).to be_stop
    end

    it 'executes twice without initialize execution_interval' do
      expect(job).to receive(:perform_job).twice
      job.perform.join
      thread = job.perform.join
      expect(thread).to be_stop
    end

    it 'calls perform of performer' do
      expect(TestJob).to receive(:new).with(no_args)
      thread = job.perform.join
      expect(thread).to be_stop
    end

    it 'calls perform of performer with data' do
      test_job = double
      expect(TestJob).to receive(:new).and_return(test_job)
      expect(test_job).to receive(:perform).with({ 'some' => 'data' })
      thread = job_with_args.perform.join
      expect(thread).to be_stop
    end
  end

  describe '#description' do
    it 'returns job identificator' do
      expect(job.description).to eql('Perform TestJob every 2 days at 15:00')
    end
  end

  describe '#save' do
    it 'saves new job to DB' do
      expect(Crono::CronoJob.where(job_id: job.job_id)).to_not exist
      job.save
      expect(Crono::CronoJob.where(job_id: job.job_id)).to exist
    end

    it 'updates saved job' do
      job.last_performed_at = Time.zone.now
      job.healthy = true
      job.job_args = JSON.generate([{ some: 'data' }])
      job.save
      crono_job = Crono::CronoJob.find_by(job_id: job.job_id)
      expect(crono_job.last_performed_at.utc.to_s).to eql job.last_performed_at.utc.to_s
      expect(crono_job.healthy).to be true
    end

    it 'saves log' do
      message = 'test message'
      job.send(:log, message)
      job.save
      expect(job.send(:model).reload.log).to include message
      expect(job.job_log.string).to be_empty
    end

    it 'does not truncate log if not specified' do
      log = (1..100).map { |n| "line #{n}" }.join("\n")
      job = described_class.new(TestJob, period, [])
      job.send(:log, log)
      job.save
      expect(job.send(:model).reload.log.lines.size).to be >= log.lines.size
    end

    it 'truncates log if specified' do
      log = (1..100).map { |n| "line #{n}" }.join("\n")
      job = described_class.new(TestJob, period, [], truncate_log: 50)
      job.send(:log, log)
      job.save
      expect(job.send(:model).reload.log.lines.size).to be 50
    end

    it 'caps the log at DEFAULT_LOG_LINES when no truncate_log given' do
      lines = Crono::Job::DEFAULT_LOG_LINES + 10
      log = (1..lines).map { |n| "line #{n}" }.join("\n")
      job = described_class.new(TestJob, period, [])
      job.send(:log, log)
      job.save
      expect(job.send(:model).reload.log.lines.size).to be Crono::Job::DEFAULT_LOG_LINES
    end
  end

  describe '#load' do
    before do
      @saved_last_performed_at = job.last_performed_at = Time.zone.now
      job.save
    end

    it 'loads last_performed_at from DB' do
      job = described_class.new(TestJob, period, job_args)
      job.load
      expect(job.last_performed_at.utc.to_s).to eql @saved_last_performed_at.utc.to_s # rubocop:disable RSpec/InstanceVariable
    end
  end

  describe '#log' do
    it 'writes log messages to both common and job log' do
      message = 'Test message'
      job.logfile = File::NULL
      expect(job.logger).to receive(:add).with(Logger::INFO, message)
      expect(job.job_logger).to receive(:add).with(Logger::INFO, message)
      job.send(:log, message)
    end

    it 'writes job log to Job#job_log' do
      message = 'Test message'
      job.send(:log, message)
      expect(job.job_log.string).to include(message)
    end
  end

  describe '#log_error' do
    it 'calls log with ERROR severity' do
      message = 'Test message'
      expect(job).to receive(:log).with(message, Logger::ERROR)
      job.send(:log_error, message)
    end
  end

  describe '#model' do
    it 'recovers by re-finding the row when a concurrent insert wins the race' do
      existing = Crono::CronoJob.create!(job_id: job.job_id)
      allow(Crono::CronoJob).to receive(:find_or_create_by)
        .and_raise(ActiveRecord::RecordNotUnique)

      expect(job.send(:model)).to eq existing
    end
  end

  describe '#perform_before_interval?' do
    it 'skips execution when another node performed within the interval' do
      job.execution_interval = 5.minutes
      record = Crono::CronoJob.find_or_create_by(job_id: job.job_id)
      # Simulate another node having just run it: updated_at diverges from
      # created_at and is more recent than the execution interval.
      record.update_columns(updated_at: 1.minute.ago)

      expect(job.send(:perform_before_interval?)).to be true
    end
  end
end
