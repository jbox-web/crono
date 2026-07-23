# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Crono::Launcher do
  let(:launcher) { described_class.new(check_port: 0) }

  before do
    Crono.logger = Logger.new(File::NULL)
    # Neutralize the infinite worker loops so the threads finish immediately.
    allow(launcher).to receive(:start_heartbeat)
    allow(launcher).to receive(:start_poller)
    allow(launcher).to receive(:start_socket)
  end

  describe '#run' do
    it 'spawns the three worker threads' do
      launcher.run

      expect(launcher.instance_variable_get(:@heartbeat)).to be_a(Thread)
      expect(launcher.instance_variable_get(:@poller)).to be_a(Thread)
      expect(launcher.instance_variable_get(:@socket)).to be_a(Thread)
    ensure
      launcher.stop
    end
  end

  describe '#stop' do
    it 'clears every worker thread reference' do
      launcher.run
      launcher.stop

      expect(launcher.instance_variable_get(:@heartbeat)).to be_nil
      expect(launcher.instance_variable_get(:@poller)).to be_nil
      expect(launcher.instance_variable_get(:@socket)).to be_nil
    end

    it 'is safe to call when nothing was started' do
      expect { launcher.stop }.to_not raise_error
    end
  end
end
