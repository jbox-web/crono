# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Crono do
  describe '.start_watchdog' do
    let(:logger) { instance_double(Logger, info: nil, error: nil) }

    before { allow(described_class).to receive(:logger).and_return(logger) }

    around do |example|
      original = ENV.fetch('WATCHDOG_USEC', nil)
      example.run
      original.nil? ? ENV.delete('WATCHDOG_USEC') : ENV['WATCHDOG_USEC'] = original
    end

    it 'logs an error and spawns no thread when the interval is too fast' do
      ENV['WATCHDOG_USEC'] = '500000' # < 1_000_000
      expect(Thread).to_not receive(:new)
      expect(logger).to receive(:error).with(/too fast/)

      described_class.start_watchdog
    end

    it 'pings systemd every half of the watchdog interval' do
      ENV['WATCHDOG_USEC'] = '2000000' # 2s -> ping every 1.0s
      allow(described_class).to receive(:sleep)
      # Break out of the otherwise infinite loop after the first ping:
      # Kernel#loop rescues StopIteration cleanly.
      allow(Crono::SdNotify).to receive(:watchdog).and_raise(StopIteration)

      captured = nil
      allow(Thread).to receive(:new) { |&blk| captured = blk }

      described_class.start_watchdog
      captured.call

      expect(logger).to have_received(:info).with(/every 1.0 sec/)
      expect(Crono::SdNotify).to have_received(:watchdog).once
    end
  end
end
