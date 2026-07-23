# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Crono::Util do
  # Minimal host exposing the #config that Util#fire_event relies on.
  let(:host_class) do
    Class.new do
      include Crono::Util

      attr_reader :config

      def initialize
        @config = Crono::Config.new
      end
    end
  end

  let(:host) { host_class.new }

  describe '#fire_event' do
    it 'runs every registered block for the event' do
      calls = []
      host.config.on(:startup) { calls << :a }
      host.config.on(:startup) { calls << :b }

      host.fire_event(:startup)

      expect(calls).to eq(%i[a b])
    end

    it 'swallows a block error when reraise is not requested' do
      host.config.on(:shutdown) { raise 'boom' }

      expect { host.fire_event(:shutdown) }.to_not raise_error
    end

    it 'reraises the original error (not a NameError) when reraise is requested' do
      host.config.on(:startup) { raise ArgumentError, 'boom' }

      expect { host.fire_event(:startup, reraise: true) }
        .to raise_error(ArgumentError, 'boom')
    end

    it 'runs blocks in reverse order when reverse is requested' do
      calls = []
      host.config.on(:shutdown) { calls << :a }
      host.config.on(:shutdown) { calls << :b }

      host.fire_event(:shutdown, reverse: true)

      expect(calls).to eq(%i[b a])
    end
  end

  describe '#safe_thread' do
    it 'runs the block in a thread named after the argument' do
      seen_name = nil
      thread = host.safe_thread('worker') { seen_name = Thread.current.name }
      thread.join

      expect(seen_name).to eq 'worker'
    end
  end
end
