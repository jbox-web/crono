# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Crono::Interval do
  describe '.parse' do
    it 'parses an Array of two values' do
      interval = described_class.parse(['09:00', '17:00'])
      expect(interval.from.to_s).to eq '09:00'
      expect(interval.to.to_s).to eq '17:00'
    end

    it 'parses a Hash with :from and :to keys' do
      interval = described_class.parse(from: '09:00', to: '17:00')
      expect(interval.from.to_s).to eq '09:00'
      expect(interval.to.to_s).to eq '17:00'
    end

    it 'parses a String of the form "from-to"' do
      interval = described_class.parse('09:00-17:00')
      expect(interval.from.to_s).to eq '09:00'
      expect(interval.to.to_s).to eq '17:00'
    end

    it 'raises on an unknown format' do
      expect { described_class.parse(42) }
        .to raise_error(/Unknown interval format/)
    end
  end

  describe '#to_s' do
    it 'renders as "from-to"' do
      expect(described_class.parse('09:00-17:00').to_s).to eq '09:00-17:00'
    end
  end
end
