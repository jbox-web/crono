# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Crono::TimeOfDay do
  describe '.parse' do
    it 'parses a String' do
      tod = described_class.parse('08:30')
      expect([tod.hour, tod.min]).to eq [8, 30]
    end

    it 'parses a Hash of hour/min' do
      tod = described_class.parse(hour: 8, min: 30)
      expect([tod.hour, tod.min]).to eq [8, 30]
    end

    it 'parses a Time' do
      tod = described_class.parse(Time.utc(2020, 1, 1, 8, 30))
      expect([tod.hour, tod.min]).to eq [8, 30]
    end

    it 'raises on an unknown format' do
      expect { described_class.parse(42) }
        .to raise_error(/Unknown TimeOfDay format/)
    end
  end

  describe '#to_s' do
    it 'zero-pads hour and minute' do
      expect(described_class.parse('08:05').to_s).to eq '08:05'
    end
  end
end
