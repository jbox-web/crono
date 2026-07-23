# frozen_string_literal: true

module Crono
  # Period describe frequency of jobs
  class Period
    DAYS = %i[monday tuesday wednesday thursday friday saturday sunday].freeze

    def initialize(period, at: nil, on: nil, within: nil)
      @period = period
      @at_hour, @at_min = parse_at(at) if at
      @interval = Interval.parse(within) if within
      @on = parse_on(on) if on
    end

    # Computes the next run time. A `within:` interval pushes the result into the
    # allowed time-of-day window; `on:` aligns it to a weekday; `at:` fixes the
    # hour/minute. With `since:` (the last run) it advances from that point,
    # otherwise it uses the first upcoming occurrence. Never returns a past time:
    # falls back to now when the computed time has already elapsed.
    def next(since: nil) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Metrics/PerceivedComplexity
      if @interval
        if since
          @next = @interval.next_within(since, @period)
        else
          return initial_next if @interval.within?(initial_next)

          @next = @interval.next_within(initial_next, @period)
        end
      else
        return initial_next unless since

        @next = @period.since(since)
      end

      @next = @next.beginning_of_week.advance(days: @on) if @on
      @next = @next.change(time_atts)
      return @next if @next.future?

      Time.zone.now
    end

    def description
      desc = "every #{@period.inspect}"
      desc += " between #{@interval.from} and #{@interval.to} UTC" if @interval
      desc += format(' at %.2i:%.2i', @at_hour, @at_min) if @at_hour && @at_min # rubocop:disable Style/FormatStringToken
      desc += " on #{DAYS[@on].capitalize}" if @on
      desc
    end

    private

      # First candidate run at the configured time-of-day: today if still in the
      # future, otherwise one period from now.
      def initial_next
        next_time = initial_day.change(time_atts)
        return next_time if next_time.future?

        @period.from_now.change(time_atts)
      end

      # Like #initial_next but anchored to the configured weekday (@on).
      def initial_day
        return Time.zone.now unless @on

        day = Time.zone.now.beginning_of_week.advance(days: @on)
        day = day.change(time_atts)
        return day if day.future?

        @period.from_now.beginning_of_week.advance(days: @on)
      end

      def parse_on(on)
        day_number = DAYS.index(on)
        raise "Wrong 'on' day" unless day_number
        raise "period should be at least 1 week to use 'on'" if @period < 1.week

        day_number
      end

      def parse_at(at) # rubocop:disable Metrics/MethodLength
        if @period < 1.day && (at.is_a?(String) || (at.is_a?(Hash) && at[:hour]))
          raise "period should be at least 1 day to use 'at' with specified hour"
        end

        case at
        when String
          time = Time.zone.parse(at)
          [time.hour, time.min]
        when Hash
          [at[:hour], at[:min]]
        else
          raise "Unknown 'at' format"
        end
      end

      # nil hour/min are dropped so #change leaves the current time-of-day
      # untouched when `at:` was not configured.
      def time_atts
        { hour: @at_hour, min: @at_min }.compact
      end

  end
end
