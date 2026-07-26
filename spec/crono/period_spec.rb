# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Crono::Period do
  describe '#description' do
    it 'returns period description' do
      period = described_class.new(1.week, on: :monday, at: '15:20')
      expected_description =
        if ActiveSupport::VERSION::MAJOR >= 5
          'every 1 week at 15:20 on Monday'
        else
          'every 7 days at 15:20 on Monday'
        end
      expect(period.description).to eql(expected_description)
    end

    it 'includes the interval when within is set' do
      period = described_class.new(1.week, within: '08:00-16:00')
      expect(period.description).to include('between 08:00 and 16:00 UTC')
    end

    it 'reports the clock alignment when aligned is set' do
      period = described_class.new(5.minutes, aligned: true)
      expect(period.description).to eql('every 5 minutes aligned')
    end
  end

  describe '#next' do
    context 'when in weakly basis' do
      it "raises error if 'on' is wrong" do
        expect { described_class.new(7.days, on: :bad_day) }
          .to raise_error(RuntimeError).with_message("Wrong 'on' day")
      end

      it 'raises error when period is less than 1 week' do
        expect { described_class.new(6.days, on: :monday) }
          .to raise_error(RuntimeError).with_message("period should be at least 1 week to use 'on'")
      end

      it "returns a 'on' day" do
        period = described_class.new(1.week, on: :thursday, at: '15:30')
        current_week = Time.zone.now.beginning_of_week
        last_run_time = current_week.advance(days: 1) # last run on the tuesday
        next_run_at = Time.zone.now.next_week.advance(days: 3).change(hour: 15, min: 30)
        expect(period.next(since: last_run_time)).to eql(next_run_at)
      end

      it "returns a next week day 'on'" do
        period = described_class.new(1.week, on: :thursday)
        Timecop.freeze(Time.zone.now.beginning_of_week.advance(days: 4)) do
          expect(period.next).to eql(Time.zone.now.next_week.advance(days: 3))
        end
      end

      it 'returns a current week day on the first run if not too late' do
        period = described_class.new(7.days, on: :tuesday)
        beginning_of_the_week = Time.zone.now.beginning_of_week
        tuesday = beginning_of_the_week.advance(days: 1)
        Timecop.freeze(beginning_of_the_week) do
          expect(period.next).to eql(tuesday)
        end
      end

      it 'returns today on the first run if not too late' do
        period = described_class.new(1.week, on: :sunday, at: '22:00')
        Timecop.freeze(Time.zone.now.beginning_of_week.advance(days: 6)
                           .change(hour: 21, min: 0)) do
          expect(period.next).to eql(
            Time.zone.now.beginning_of_week.advance(days: 6).change(hour: 22, min: 0)
          )
        end
      end
    end

    context 'when in daily basis' do
      it 'returns Time.zone.now if the next time in past' do
        period = described_class.new(1.day, at: '06:00')
        expect(period.next(since: 2.days.ago).to_s).to eql(Time.zone.now.to_s)
      end

      it 'returns time 2 days from now' do
        period = described_class.new(2.day)
        expect(period.next.to_s).to eql(2.days.from_now.to_s)
      end

      it "sets time to 'at' time as a string" do
        # Frozen at midday so `10.minutes.ago` can't wrap past midnight and make
        # today's `at` time land in the future.
        Timecop.freeze(Time.zone.local(2024, 6, 15, 12, 34, 0)) do
          time = 10.minutes.ago
          at = [time.hour, time.min].join(':')
          period = described_class.new(2.days, at: at)
          expect(period.next.to_s).to eql(2.days.from_now.change(hour: time.hour, min: time.min).to_s)
        end
      end

      it "sets time to 'at' time as a hash" do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 12, 34, 0)) do
          time = 10.minutes.ago
          at = { hour: time.hour, min: time.min }
          period = described_class.new(2.days, at: at)
          expect(period.next.to_s).to eql(2.days.from_now.change(at).to_s)
        end
      end

      it "raises error when 'at' is wrong" do
        expect {
          described_class.new(2.days, at: 1)
        }.to raise_error(RuntimeError).with_message("Unknown 'at' format")
      end

      it 'raises error when period is less than 1 day' do
        expect {
          described_class.new(5.hours, at: '15:30')
        }.to raise_error(RuntimeError).with_message("period should be at least 1 day to use 'at' with specified hour")
      end

      it 'raises error when period is less than 1 day with a Hash `at`' do
        expect {
          described_class.new(5.hours, at: { hour: 15, min: 30 })
        }.to raise_error(RuntimeError).with_message("period should be at least 1 day to use 'at' with specified hour")
      end

      it 'returns time in relation to last time' do
        period = described_class.new(2.days)
        expect(period.next(since: 1.day.ago).to_s).to eql(1.day.from_now.to_s)
      end

      it 'returns today time if it is first run and not too late' do
        # Frozen at midday so `10.minutes.from_now` can't wrap past midnight and
        # push today's `at` time into the past.
        Timecop.freeze(Time.zone.local(2024, 6, 15, 12, 34, 0)) do
          time = 10.minutes.from_now
          at = { hour: time.hour, min: time.min }
          period = described_class.new(2.days, at: at)
          expect(period.next.utc.to_s).to eql(Time.zone.now.change(at).utc.to_s)
        end
      end
    end

    context 'when in hourly basis' do
      it 'returns next hour minutes if current hour minutes passed' do
        Timecop.freeze(Time.zone.now.beginning_of_hour.advance(minutes: 20)) do
          period = described_class.new(1.hour, at: { min: 15 })
          expect(period.next.utc.to_s).to eql 1.hour.from_now.beginning_of_hour.advance(minutes: 15).utc.to_s
        end
      end

      it 'returns current hour minutes if current hour minutes not passed yet' do
        Timecop.freeze(Time.zone.now.beginning_of_hour.advance(minutes: 10)) do
          period = described_class.new(1.hour, at: { min: 15 })
          expect(period.next.utc.to_s).to eql Time.zone.now.beginning_of_hour.advance(minutes: 15).utc.to_s
        end
      end

      it 'returns next hour minutes within the given interval' do
        Timecop.freeze(Time.zone.now.change(hour: 16, min: 10)) do
          period = described_class.new(1.hour, at: { min: 15 }, within: '08:00-16:00')
          expect(period.next.utc.to_s).to eql Time.zone.now.tomorrow.change(hour: 8, min: 15).utc.to_s
        end
        Timecop.freeze(Time.zone.now.change(hour: 16, min: 10)) do
          period = described_class.new(1.hour, at: { min: 15 }, within: '23:00-07:00')
          expect(period.next.utc.to_s).to eql Time.zone.now.change(hour: 23, min: 15).utc.to_s
        end
      end

      it 'advances from the last run into the interval when since is given' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 12, 0, 0)) do
          period = described_class.new(1.hour, within: '08:00-16:00')
          expect(period.next(since: Time.zone.now).utc.to_s)
            .to eql Time.zone.now.change(hour: 13, min: 0).utc.to_s
        end
      end

      it 'returns the initial run directly when it already falls inside the interval' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 12, 0, 0)) do
          period = described_class.new(1.hour, within: '08:00-16:00')
          expect(period.next.utc.to_s).to eql Time.zone.now.change(hour: 13, min: 0).utc.to_s
        end
      end
    end

    context 'when not aligned' do
      it 'keeps advancing by a relative offset from the last run' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 18, 1, 37)) do
          period = described_class.new(5.minutes)
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 18, 6, 37).to_s
        end
      end

      it 'keeps advancing by a relative offset inside a within interval' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 7, 58, 12)) do
          period = described_class.new(5.minutes, within: '08:00-20:00')
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 8, 3, 12).to_s
        end
      end
    end

    context 'when aligned' do
      it 'raises when combined with at' do
        expect { described_class.new(5.minutes, aligned: true, at: { min: 15 }) }
          .to raise_error(ArgumentError)
          .with_message("'aligned' cannot be combined with 'at': 'at' already aligns runs on the clock")
      end

      it 'raises when the period is 1 day or longer' do
        expect { described_class.new(1.day, aligned: true) }
          .to raise_error(ArgumentError)
          .with_message("'aligned' requires a period shorter than 1 day; use 'at' for daily or longer periods")
      end

      it 'raises when the period divides neither 1 hour nor 1 day' do
        expect { described_class.new(7.minutes, aligned: true) }
          .to raise_error(ArgumentError)
          .with_message("'aligned' requires a period dividing 1 hour or 1 day, got 7 minutes")
      end

      it 'raises for an hourly period that does not divide 1 day' do
        expect { described_class.new(5.hours, aligned: true) }
          .to raise_error(ArgumentError)
          .with_message("'aligned' requires a period dividing 1 hour or 1 day, got 5 hours")
      end

      it 'snaps a 1 minute period to the next minute' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 18, 1, 37)) do
          period = described_class.new(1.minute, aligned: true)
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 18, 2, 0).to_s
        end
      end

      it 'snaps a 5 minutes period to the next multiple of 5 in the hour' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 18, 1, 37)) do
          period = described_class.new(5.minutes, aligned: true)
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 18, 5, 0).to_s
        end
      end

      it 'moves to the following boundary when since sits exactly on one' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 18, 5, 0)) do
          period = described_class.new(5.minutes, aligned: true)
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 18, 10, 0).to_s
        end
      end

      it 'rolls a 15 minutes period over to the next hour' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 18, 46, 12)) do
          period = described_class.new(15.minutes, aligned: true)
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 19, 0, 0).to_s
        end
      end

      it 'anchors a multi-hour period on midnight' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 18, 1, 37)) do
          period = described_class.new(2.hours, aligned: true)
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 20, 0, 0).to_s
        end
      end

      it 'aligns the very first run too, before any job has been performed' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 18, 1, 37)) do
          period = described_class.new(5.minutes, aligned: true)
          expect(period.next.to_s).to eql Time.zone.local(2024, 6, 15, 18, 5, 0).to_s
        end
      end

      it 'keeps sub-hourly boundaries correct across a spring-forward DST shift' do
        Time.use_zone('Europe/Paris') do
          Timecop.freeze(Time.zone.local(2024, 3, 31, 1, 52, 30)) do
            period = described_class.new(15.minutes, aligned: true)
            expect(period.next(since: Time.zone.now).to_s)
              .to eql Time.zone.local(2024, 3, 31, 3, 0, 0).to_s
          end
        end
      end

    end

    context 'when aligned within an interval' do
      it 'snaps to the boundary that opens the window' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 7, 58, 12)) do
          period = described_class.new(5.minutes, aligned: true, within: '08:00-20:00')
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 8, 0, 0).to_s
        end
      end

      it 'walks to the next day when the window has closed' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 19, 58, 0)) do
          period = described_class.new(5.minutes, aligned: true, within: '08:00-20:00')
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 16, 8, 0, 0).to_s
        end
      end

      it 'aligns the very first run inside the window' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 7, 58, 12)) do
          period = described_class.new(5.minutes, aligned: true, within: '08:00-20:00')
          expect(period.next.to_s).to eql Time.zone.local(2024, 6, 15, 8, 0, 0).to_s
        end
      end

      it 'returns the aligned initial run when it already falls inside the window' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 12, 1, 37)) do
          period = described_class.new(5.minutes, aligned: true, within: '08:00-20:00')
          expect(period.next.to_s).to eql Time.zone.local(2024, 6, 15, 12, 5, 0).to_s
        end
      end

      it 'enters a window that wraps past midnight' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 21, 47, 10)) do
          period = described_class.new(30.minutes, aligned: true, within: '22:00-06:00')
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 15, 22, 0, 0).to_s
        end
      end

      it 'crosses midnight inside a wrapping window' do
        Timecop.freeze(Time.zone.local(2024, 6, 15, 23, 47, 0)) do
          period = described_class.new(30.minutes, aligned: true, within: '22:00-06:00')
          expect(period.next(since: Time.zone.now).to_s)
            .to eql Time.zone.local(2024, 6, 16, 0, 0, 0).to_s
        end
      end
    end
  end
end
