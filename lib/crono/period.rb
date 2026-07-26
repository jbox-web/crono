# frozen_string_literal: true

module Crono
  # Period describe frequency of jobs
  class Period
    DAYS = %i[monday tuesday wednesday thursday friday saturday sunday].freeze

    def initialize(period, at: nil, on: nil, within: nil, aligned: false)
      @period = period
      @aligned = aligned
      # Validated before parse_at so that `aligned:` + `at:` reports the
      # combination error rather than parse_at's period-length error.
      validate_aligned!(at) if aligned
      @at_hour, @at_min = parse_at(at) if at
      @interval = Interval.parse(within) if within
      @on = parse_on(on) if on
    end

    # Computes the next run time. A `within:` interval pushes the result into the
    # allowed time-of-day window; `on:` aligns it to a weekday; `at:` fixes the
    # hour/minute; `aligned:` snaps it to clock boundaries. With `since:` (the
    # last run) it advances from that point, otherwise it uses the first upcoming
    # occurrence. Never returns a past time: falls back to now when the computed
    # time has already elapsed.
    def next(since: nil) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Metrics/PerceivedComplexity
      if @interval
        if since
          @next = @interval.next_within(since, @period, advance_strategy)
        else
          return initial_next if @interval.within?(initial_next)

          @next = @interval.next_within(initial_next, @period, advance_strategy)
        end
      else
        return initial_next unless since

        @next = advance_from(since)
      end

      @next = @next.beginning_of_week.advance(days: @on) if @on
      @next = @next.change(time_atts)
      return @next if @next.future?

      Time.zone.now
    end

    def description
      desc = "every #{@period.inspect}"
      desc += ' aligned' if @aligned
      desc += " between #{@interval.from} and #{@interval.to} UTC" if @interval
      desc += format(' at %.2i:%.2i', @at_hour, @at_min) if @at_hour && @at_min # rubocop:disable Style/FormatStringToken
      desc += " on #{DAYS[@on].capitalize}" if @on
      desc
    end

    private

      # One step forward from `time`: a clock boundary when aligned, the plain
      # relative offset otherwise.
      def advance_from(time)
        return aligned_next(time) if @aligned

        @period.since(time)
      end

      # How #next steps forward inside a `within:` window: nil keeps Interval's
      # historical relative arithmetic, a lambda makes it hop from one clock
      # boundary to the next.
      def advance_strategy
        return nil unless @aligned

        ->(time) { aligned_next(time) }
      end

      # Smallest clock boundary strictly after `since`. Sub-hourly periods are
      # anchored on the start of the hour rather than on midnight: DST shifts
      # are whole hours, so an hour-anchored grid stays correct on transition
      # days, whereas a midnight anchor would produce boundaries offset by the
      # shift for the rest of that day.
      def aligned_next(since)
        step = @period.to_i
        anchor = step < 1.hour ? since.beginning_of_hour : since.beginning_of_day
        elapsed = since.to_i - anchor.to_i
        anchor + (((elapsed / step) + 1) * step)
      end

      def validate_aligned!(at)
        raise ArgumentError, "'aligned' cannot be combined with 'at': 'at' already aligns runs on the clock" if at

        if @period >= 1.day
          raise ArgumentError, "'aligned' requires a period shorter than 1 day; use 'at' for daily or longer periods"
        end

        step = @period.to_i
        return if (1.hour.to_i % step).zero? || (1.day.to_i % step).zero?

        raise ArgumentError, "'aligned' requires a period dividing 1 hour or 1 day, got #{@period.inspect}"
      end

      # First candidate run at the configured time-of-day: today if still in the
      # future, otherwise one period from now. When aligned, `at:` is rejected and
      # `on:` is unreachable (it needs a period of at least a week), so there is no
      # time-of-day to preserve: the first run is just the next clock boundary,
      # which is always in the future.
      def initial_next
        return aligned_next(Time.zone.now) if @aligned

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
